import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/config/permissions.dart';
import 'package:stock_management/screens/shelves/shelf_board.dart';
import 'package:stock_management/screens/shelves/shelves_screen.dart';

import '../../helpers/firebase_test_setup.dart';
import 'shelves_test_app.dart';

const _shop = [
  ('Parle-G 70g', 'Biscuits', 'Parle'),
  ('Oreo 120g', 'Biscuits', 'Cadbury'),
  ('Marie Gold', 'Biscuits', 'Britannia'),
  ('Lux Soap', 'Soap', 'HUL'),
  ('Dove Soap', 'Soap', 'HUL'),
  ('Good Day Biscuits', '', 'Britannia'),
  ('Hide & Seek Biscuits', '', 'Parle'),
];

void main() {
  setUpAll(setupFirebaseForTests);

  Future<ShelvesTestApp> open({
    List<String> categories = const ['Biscuits', 'Soap', 'Dairy'],
    List<String> companies = const ['Parle', 'Cadbury', 'Britannia', 'HUL'],
    List<(String, String, String)> goods = _shop,
  }) => ShelvesTestApp.open(
    categories: categories,
    companies: companies,
    goods: goods,
  );

  Future<void> tap(WidgetTester tester, Finder what) async {
    await tester.ensureVisible(what);
    await tester.pumpAndSettle();
    await tester.tap(what);
    await tester.pumpAndSettle();
  }

  Finder board(String name) =>
      find.byWidgetPredicate((w) => w is ShelfBoard && w.shelf.name == name);
  int on(WidgetTester tester, String name) =>
      tester.widget<ShelfBoard>(board(name)).shelf.goods.length;

  testWidgets('every shelf with goods is a board, the empty ones wait below', (
    tester,
  ) async {
    final app = await open();
    await app.show(tester);
    expect(board('Biscuits'), findsOneWidget);
    expect(on(tester, 'Soap'), 2);
    expect(board('Dairy'), findsNothing);
    expect(find.text('1 shelf is empty'), findsOneWidget);
    expect(find.text('Dairy'), findsOneWidget);
  });

  testWidgets('one tap puts away what the app knows, one tap puts it back', (
    tester,
  ) async {
    final app = await open();
    await app.show(tester);
    expect(find.text('2 products are on no shelf'), findsOneWidget);
    expect(find.text('2 of them could go on Biscuits.'), findsOneWidget);
    await tap(tester, find.text('Put 2 on Biscuits'));

    expect(on(tester, 'Biscuits'), 5);
    expect(find.text('2 products are on Biscuits now.'), findsOneWidget);
    expect((await app.stands('Good Day Biscuits')).$2, 'Biscuits');
    expect(find.textContaining('on no shelf'), findsNothing);

    await tester.tap(find.widgetWithText(TextButton, 'Put back').first);
    await tester.pumpAndSettle();
    expect(on(tester, 'Biscuits'), 3);
    expect((await app.stands('Good Day Biscuits')).$1, '');
    expect(find.text('2 products are on no shelf'), findsOneWidget);
  });

  testWidgets('some goods go on a shelf of their own', (tester) async {
    final app = await open();
    await app.show(tester);
    await tap(tester, board('Biscuits'));
    expect(find.text('3 products'), findsOneWidget);
    await tester.tap(find.byKey(const Key('pick-Oreo 120g')));
    await tester.tap(find.byKey(const Key('pick-Marie Gold')));
    await tester.pumpAndSettle();
    expect(find.text('2 picked'), findsOneWidget);
    await tester.tap(find.byKey(const Key('shelf-move')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('shelf-name')),
      'Cream biscuits',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('New shelf "Cream biscuits"'));
    await tester.pumpAndSettle();

    expect(find.text('2 products are on Cream biscuits now.'), findsOneWidget);
    expect(find.text('1 product'), findsOneWidget);
    expect((await app.stands('Oreo 120g')).$2, 'Cream biscuits');
    expect(await app.shelves(), contains('Cream biscuits'));
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(on(tester, 'Cream biscuits'), 2);
    // What came last stands in front.
    expect(tester.widget<ShelfBoard>(board('Cream biscuits')).fresh, {
      'Oreo 120g',
      'Marie Gold',
    });
  });

  testWidgets('a name that is nearly there is asked about first', (
    tester,
  ) async {
    final app = await open();
    await app.show(tester);
    await tap(tester, board('Soap'));
    await tester.tap(find.byKey(const Key('pick-Lux Soap')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('shelf-move')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('shelf-name')), 'biscuit');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('new-shelf')));
    await tester.pumpAndSettle();
    expect(
      find.text('You have Biscuits already. Is it the same?'),
      findsOneWidget,
    );
    await tester.tap(find.text('Yes, on Biscuits'));
    await tester.pumpAndSettle();
    expect((await app.stands('Lux Soap')).$2, 'Biscuits');
    expect(await app.shelves(), ['Biscuits', 'Dairy', 'Soap']);
  });

  testWidgets('two names of one shelf are put together and parted again', (
    tester,
  ) async {
    final app = await open(
      categories: ['Biscuit', 'Biscuits', 'Soap'],
      goods: [..._shop.take(5), ('Rusk', 'Biscuit', '')],
    );
    await app.show(tester);
    expect(find.text('These look the same'), findsOneWidget);
    await tap(tester, find.byKey(const Key('twins-join')));
    expect(await app.shelves(), ['Biscuits', 'Soap']);
    expect((await app.stands('Rusk')), ('biscuits', 'Biscuits', ''));
    expect(find.text('These look the same'), findsNothing);
    expect(on(tester, 'Biscuits'), 4);

    // Days later, from the list of last changes.
    await tap(
      tester,
      find.descendant(
        of: find.ancestor(
          of: find.text('Biscuit and Biscuits put together'),
          matching: find.byType(Row),
        ),
        matching: find.text('Put back'),
      ),
    );
    expect(await app.shelves(), ['Biscuit', 'Biscuits', 'Soap']);
    expect((await app.stands('Rusk')).$2, 'Biscuit');
  });

  testWidgets('the open shelf that goes says so all the same, with a way back', (
    tester,
  ) async {
    final app = await open(
      categories: ['Biscuit', 'Biscuits', 'Soap'],
      goods: [..._shop.take(5), ('Rusk', 'Biscuit', '')],
    );
    await app.show(tester);
    await tap(tester, board('Biscuit'));
    // The page hears that the shelf is gone before it hears that it worked. It
    // was taken down, and what it had to say with it.
    app.answersAfter = const Duration(milliseconds: 400);
    await tester.tap(find.byTooltip('More'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Put all on another shelf'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Biscuits').last);
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(await app.shelves(), ['Biscuits', 'Soap']);
    expect(
      find.text('1 product of Biscuit is on Biscuits now.'),
      findsOneWidget,
    );
    app.answersAfter = null;
    await tester.tap(find.widgetWithText(TextButton, 'Put back').first);
    await tester.pumpAndSettle();
    expect(await app.shelves(), ['Biscuit', 'Biscuits', 'Soap']);
  });

  group('what sellers get for a category', () {
    Future<ShelvesTestApp> shop(
      List<(String shelf, double percent)> rates, {
      double usual = 2,
      int plans = 1,
    }) async {
      final app = await open(
        categories: ['Biscuit', 'Biscuits', 'Soap'],
        goods: [..._shop.take(5), ('Rusk', 'Biscuit', '')],
      );
      for (var i = 0; i < plans; i++) {
        await app.col('commissionPlans').doc('p$i').set({
          'name': 'Counter',
          'defaultPercent': usual,
          'isActive': true,
          'categoryRates': [
            for (final (shelf, percent) in rates)
              {'categoryId': shelf, 'categoryName': shelf, 'percent': percent},
          ],
        });
      }
      return app;
    }

    Future<void> join(WidgetTester tester) =>
        tap(tester, find.byKey(const Key('twins-join')));

    testWidgets('changes when it goes into another, and that is said', (
      tester,
    ) async {
      final app = await shop([('biscuit', 5)]);
      await app.show(tester);
      await join(tester);
      expect(
        find.text(
          '1 product of Biscuit is on Biscuits now. By "Counter" sellers get '
          '2% for it now, not 5%.',
        ),
        findsOneWidget,
      );
      // To the last number.
      final said = tester.renderObject<RenderParagraph>(
        find.descendant(
          of: find.textContaining('sellers get'),
          matching: find.byType(RichText),
        ),
      );
      expect(said.didExceedMaxLines, isFalse);
      await tester.tap(find.widgetWithText(TextButton, 'Put back').first);
      await tester.pumpAndSettle();
      expect(await app.shelves(), ['Biscuit', 'Biscuits', 'Soap']);
    });

    testWidgets('is not spoken of when it stays the same', (tester) async {
      for (final rates in [
        <(String, double)>[],
        [('biscuit', 2.0)],
        [('biscuit', 3.5), ('biscuits', 3.5)],
        [('soap', 9.0)],
      ]) {
        final app = await shop(rates);
        await app.show(tester);
        await join(tester);
        expect(
          find.text('1 product of Biscuit is on Biscuits now.'),
          findsOneWidget,
          reason: '$rates',
        );
      }
    });

    testWidgets('in more than one plan, or for eyes that may not see it', (
      tester,
    ) async {
      final two = await shop([('biscuits', 7.5)], plans: 2);
      await two.show(tester);
      await join(tester);
      expect(find.textContaining('Look at Commissions.'), findsOneWidget);

      final other = await shop([('biscuits', 7.5)]);
      await other.show(
        tester,
        rights: {
          ...writesProducts,
          AppPermissions.manageCategories,
          AppPermissions.manageCompanySettings,
        },
      );
      await join(tester);
      expect(
        find.text('1 product of Biscuit is on Biscuits now.'),
        findsOneWidget,
      );
    });
  });

  testWidgets('"they differ" is kept and not asked again', (tester) async {
    final app = await open(
      categories: ['Biscuit', 'Biscuits'],
      goods: const [('Rusk', 'Biscuit', ''), ('Oreo', 'Biscuits', '')],
    );
    await app.show(tester);
    await tap(tester, find.text('No, they differ'));
    expect(find.text('These look the same'), findsNothing);
    await app.show(tester);
    expect(find.text('These look the same'), findsNothing);
    expect(await app.shelves(), ['Biscuit', 'Biscuits']);
  });

  testWidgets('empty shelves are swept away, and come back', (tester) async {
    final app = await open(categories: ['Biscuits', 'Soap', 'Dairy', 'Baby']);
    await app.show(tester);
    await tap(tester, find.byKey(const Key('sweep')));
    expect(await app.shelves(), ['Biscuits', 'Soap']);
    expect(find.text('2 empty shelves are gone.'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, 'Put back').first);
    await tester.pumpAndSettle();
    expect(await app.shelves(), ['Baby', 'Biscuits', 'Dairy', 'Soap']);
  });

  testWidgets('a new name reaches the goods, that of another shelf joins', (
    tester,
  ) async {
    final app = await open();
    await app.show(tester);
    await tap(tester, board('Soap'));
    await tester.tap(find.text('Rename'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('shelf-new-name')), 'Sabun');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect((await app.stands('Lux Soap')).$2, 'Sabun');
    expect(find.text('Sabun'), findsWidgets);

    await tester.tap(find.text('Rename'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('shelf-new-name')), 'BISCUITS');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(
      find.text(
        'You have Biscuits already, with 3 products. Put both together?',
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('Put together'));
    await tester.pumpAndSettle();
    expect(await app.shelves(), ['Biscuits', 'Dairy']);
    // The open shelf is gone, so the wall is there again.
    expect(on(tester, 'Biscuits'), 5);
  });

  testWidgets('a new shelf opens with what could stand on it', (tester) async {
    final app = await open(categories: ['Soap'], goods: _shop);
    await app.show(tester);
    await tester.tap(find.byKey(const Key('new-shelf-button')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('new-shelf-name')), 'Biscuits');
    await tester.tap(find.text('Make it'));
    await tester.pumpAndSettle();
    expect(find.text('Pick what stands here'), findsOneWidget);
    await tester.tap(find.byKey(const Key('shelf-move')));
    await tester.pumpAndSettle();
    expect((await app.stands('Good Day Biscuits')).$2, 'Biscuits');
    expect((await app.stands('Lux Soap')).$2, 'Soap');
  });

  group('small shelves', () {
    Future<ShelvesTestApp> withSmall() => ShelvesTestApp.open(
      categories: ['Biscuits', 'Cream', 'Soap'],
      small: {'Cream': 'Biscuits'},
      goods: const [
        ('Oreo 120g', 'Cream', 'Cadbury'),
        ('Marie Gold', 'Biscuits', 'Britannia'),
        ('Parle-G 70g', 'Biscuits', 'Parle'),
        ('Lux Soap', 'Soap', 'HUL'),
      ],
    );
    Future<String> parentOf(ShelvesTestApp app, String id) async {
      final doc = await app.db
          .doc('companies/${ShelvesTestApp.company}/categories/$id')
          .get();
      return '${doc.data()?['parentId'] ?? ''}';
    }

    testWidgets('stand on their big one, and count with it', (tester) async {
      final app = await withSmall();
      await app.show(tester);
      expect(on(tester, 'Biscuits'), 3);
      expect(board('Cream'), findsNothing);
      expect(find.text('Cream 1'), findsOneWidget);
      await tap(tester, board('Biscuits'));
      expect(find.text('Oreo 120g'), findsNothing);
      await tester.tap(find.byKey(const Key('small-Cream')));
      await tester.pumpAndSettle();
      expect(find.text('Oreo 120g'), findsOneWidget);
      expect(find.text('On Biscuits · 1 product'), findsOneWidget);
      // Back to the big one, then to the wall.
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('Marie Gold'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(board('Biscuits'), findsOneWidget);
    });

    testWidgets('a new one is made of what is picked', (tester) async {
      final app = await withSmall();
      await app.show(tester);
      await tap(tester, board('Biscuits'));
      await tester.tap(find.byKey(const Key('pick-Parle-G 70g')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('shelf-move')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('shelf-name')), 'Glucose');
      await tester.pumpAndSettle();
      expect(find.text('It stays with Biscuits'), findsOneWidget);
      await tester.tap(find.byKey(const Key('new-small-shelf')));
      await tester.pumpAndSettle();
      final (id, name, _) = await app.stands('Parle-G 70g');
      expect(name, 'Glucose');
      expect(await parentOf(app, id), 'biscuits');
      expect(find.byKey(const Key('small-Glucose')), findsOneWidget);

      await tester.tap(find.widgetWithText(TextButton, 'Put back').first);
      await tester.pumpAndSettle();
      expect((await app.stands('Parle-G 70g')).$2, 'Biscuits');
      expect(await app.shelves(), ['Biscuits', 'Cream', 'Soap']);
    });

    testWidgets('a shelf is hung on another, and taken off it', (tester) async {
      final app = await withSmall();
      await app.show(tester);
      await tap(tester, board('Soap'));
      await tester.tap(find.byKey(const Key('shelf-more')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Make it a small shelf'));
      await tester.pumpAndSettle();
      // Only big ones are offered.
      expect(find.text('Cream'), findsNothing);
      await tester.tap(find.text('Biscuits').last);
      await tester.pumpAndSettle();
      expect(await parentOf(app, 'soap'), 'biscuits');
      expect((await app.stands('Lux Soap')).$2, 'Soap');

      expect(find.textContaining('On Biscuits'), findsOneWidget);
      await tester.tap(find.byKey(const Key('shelf-more')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Take it off Biscuits'));
      await tester.pumpAndSettle();
      expect(await parentOf(app, 'soap'), '');
    });

    testWidgets('they go along when the big ones are put together', (
      tester,
    ) async {
      final app = await withSmall();
      await app.show(tester);
      await tap(tester, board('Biscuits'));
      await tester.tap(find.byKey(const Key('shelf-more')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Put all on another shelf'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Soap').last);
      await tester.pumpAndSettle();
      expect(await app.shelves(), ['Cream', 'Soap']);
      expect(await parentOf(app, 'cream'), 'soap');
      expect((await app.stands('Marie Gold')).$2, 'Soap');
      expect((await app.stands('Oreo 120g')).$2, 'Cream');
      expect(on(tester, 'Soap'), 4);
    });

    testWidgets('sizes that are kinds become small shelves, once asked', (
      tester,
    ) async {
      Future<ShelvesTestApp> shop() => ShelvesTestApp.open(
        categories: ['Snacks'],
        goods: const [
          ('Bhujia', 'Snacks', ''),
          ('Sev', 'Snacks', ''),
          ('Oreo', 'Snacks', ''),
          ('Marie', 'Snacks', ''),
          ('Other', 'Snacks', ''),
        ],
        sizes: {
          'Bhujia': 'Namkeen',
          'Sev': 'Namkeen',
          'Oreo': 'Biscuits',
          'Marie': 'Biscuits',
        },
      );
      var app = await shop();
      await app.show(tester);
      await tap(tester, find.byKey(const Key('kinds-yes')));
      final (id, name, _) = await app.stands('Sev');
      expect(name, 'Namkeen');
      expect(await parentOf(app, id), 'snacks');
      expect(app.settings.sizes, isEmpty);
      expect(on(tester, 'Snacks'), 5);
      expect(find.byKey(const Key('kinds-yes')), findsNothing);
      await tester.tap(find.widgetWithText(TextButton, 'Put back').first);
      await tester.pumpAndSettle();
      expect((await app.stands('Sev')).$2, 'Snacks');
      expect(app.settings.sizes, ['Biscuits', 'Namkeen']);

      app = await shop();
      await app.show(tester);
      await tap(tester, find.text('Sizes'));
      expect(find.byKey(const Key('kinds-yes')), findsNothing);
      await app.show(tester);
      expect(find.byKey(const Key('kinds-yes')), findsNothing);
      expect(await app.shelves(), ['Snacks']);
    });
  });

  group('companies', () {
    testWidgets('three ways to write one maker become one', (tester) async {
      final app = await open(
        companies: ['Tata', 'TATA', 'Parle'],
        goods: const [
          ('Salt', 'Soap', 'Tata'),
          ('Tea', 'Soap', 'TATA'),
          ('Parle-G', 'Soap', ''),
        ],
      );
      await app.show(tester, view: ShelvesView.companies);
      await tap(tester, find.byKey(const Key('twins-join')));
      final both = {
        (await app.stands('Salt')).$3,
        (await app.stands('Tea')).$3,
      };
      expect(both, hasLength(1));
      expect(app.settings.companies, unorderedEquals([both.single, 'Parle']));

      // The maker stands in the name.
      expect(find.text('1 product has no company'), findsOneWidget);
      await tap(tester, find.text('Put 1 on Parle'));
      expect((await app.stands('Parle-G')).$3, 'Parle');
    });
  });

  group('who may do what', () {
    testWidgets('a helper who only sees products has no buttons', (
      tester,
    ) async {
      final app = await open(categories: ['Biscuit', 'Biscuits', 'Dairy']);
      await app.show(tester, rights: const {AppPermissions.viewProducts});
      expect(board('Biscuits'), findsOneWidget);
      for (final words in [
        'These look the same',
        'New shelf',
        'Sweep it away',
      ]) {
        expect(find.text(words), findsNothing, reason: words);
      }
      expect(find.textContaining('on no shelf'), findsNothing);
      await tap(tester, board('Biscuits'));
      expect(find.text('Rename'), findsNothing);
      expect(find.byKey(const Key('shelf-more')), findsNothing);
      // Nothing to pick for, so the toy opens the product as its name does.
      await tester.tap(find.byKey(const Key('pick-Oreo 120g')));
      await tester.pumpAndSettle();
      expect(app.opened.last.$1, ShelvesTestApp.productPage);
    });

    testWidgets('one who writes products down moves them, no more', (
      tester,
    ) async {
      final app = await open(categories: ['Biscuit', 'Biscuits', 'Dairy']);
      await app.show(tester, rights: writesProducts);
      expect(find.text('New shelf'), findsNothing);
      expect(find.byKey(const Key('sweep')), findsNothing);
      await tap(tester, board('Biscuits'));
      await tester.tap(find.byKey(const Key('pick-Oreo 120g')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('shelf-move')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('new-shelf')), findsNothing);
      await tester.tap(find.text('Dairy'));
      await tester.pumpAndSettle();
      expect((await app.stands('Oreo 120g')).$2, 'Dairy');
    });
  });

  testWidgets('a shop with nothing in it yet is told what this is for', (
    tester,
  ) async {
    final app = await ShelvesTestApp.open(places: const []);
    for (final (view, words) in const [
      (ShelvesView.categories, 'No shelves yet'),
      (ShelvesView.companies, 'No shelves yet'),
      (ShelvesView.places, 'No places yet'),
    ]) {
      await app.show(tester, view: view);
      expect(tester.takeException(), isNull, reason: '$view');
      expect(find.text(words), findsOneWidget);
    }
  });

  testWidgets('a search that finds nothing says so', (tester) async {
    final app = await open(
      categories: [for (var i = 0; i < 12; i++) 'Shelf $i'],
      goods: [for (var i = 0; i < 12; i++) ('Thing $i', 'Shelf 1', '')],
    );
    await app.show(tester);
    await tester.enterText(find.byKey(const Key('wall-search')), 'zzz');
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Nothing found'), findsOneWidget);
    await app.show(tester, view: ShelvesView.places);
    await tester.enterText(find.byKey(const Key('place-search')), 'zzz');
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Nothing found'), findsOneWidget);
  });

  testWidgets('two taps on "Move" move once', (tester) async {
    final app = await open();
    await app.show(tester);
    final put = find.text('Put 2 on Biscuits');
    await tester.ensureVisible(put);
    await tester.tap(put);
    await tester.tap(put, warnIfMissed: false);
    await tester.pumpAndSettle();
    final lines = [
      for (final d in (await app.col('auditLogs').get()).docs)
        if ('${d.id}'.startsWith('change_')) d.id,
    ];
    expect(lines, hasLength(1));
  });

  group('fits', () {
    const long =
        'Aashirvaad Superior MP Sharbati Whole Wheat Chakki Atta With Extra '
        'Fibre and Vitamins';
    Future<ShelvesTestApp> full() => open(
      categories: [
        'Biscuit',
        'Biscuits',
        long,
        for (var i = 0; i < 12; i++) 'Shelf with number $i',
      ],
      companies: ['Tata', 'TATA', '$long Company'],
      goods: [
        ..._shop,
        (long, long, '$long Company'),
        for (var i = 0; i < 40; i++)
          ('Product $i', i.isEven ? 'Biscuits' : 'Shelf with number 3', 'Tata'),
      ],
    );

    for (final (size, text, night) in const [
      (Size(360, 640), 1.0, false),
      (Size(360, 640), 1.3, true),
      (Size(360, 640), 2.0, false),
      (Size(768, 1024), 1.0, false),
      (Size(1028, 760), 1.0, true),
      (Size(1216, 832), 1.0, false),
      (Size(1216, 832), 1.4, false),
      (Size(1696, 1000), 1.0, false),
    ]) {
      testWidgets('${size.width.round()} wide, letters x$text', (tester) async {
        final app = await full();
        for (final view in ShelvesView.values) {
          await app.show(
            tester,
            view: view,
            size: size,
            text: text,
            night: night,
          );
          expect(tester.takeException(), isNull, reason: '$view');
          final list = find.byType(Scrollable).first;
          await tester.drag(list, const Offset(0, -900));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: '$view, further down');
          if (view == ShelvesView.places) continue;
          await tester.drag(list, const Offset(0, 2000));
          await tester.pumpAndSettle();
          // With large letters the first board is a screen further down.
          while (find.byType(ShelfBoard).evaluate().isEmpty) {
            await tester.drag(list, const Offset(0, -200));
            await tester.pumpAndSettle();
          }
          await tap(tester, find.byType(ShelfBoard).first);
          expect(tester.takeException(), isNull, reason: '$view, open');
          final toy = find.byWidgetPredicate(
            (w) => w.key.toString().startsWith("[<'pick-"),
          );
          if (toy.evaluate().isNotEmpty) {
            await tester.tap(toy.first);
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull, reason: '$view, picked');
            await tester.tap(find.byKey(const Key('shelf-move')));
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull, reason: '$view, where to');
            // Or it lies over the next one.
            tester.state<NavigatorState>(find.byType(Navigator).first).pop();
            await tester.pumpAndSettle();
          }
        }
      });
    }
  });
}
