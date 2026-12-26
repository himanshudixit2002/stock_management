import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/config/desk_menu.dart';
import 'package:stock_management/config/feature_map.dart';
import 'package:stock_management/config/routes.dart';
import 'package:stock_management/config/theme.dart';
import 'package:stock_management/utils/desk.dart';
import 'package:stock_management/widgets/animations.dart';
import 'package:stock_management/widgets/desk/desk_menu_bar.dart';
import 'package:stock_management/widgets/desk/desk_nav.dart';
import 'package:stock_management/widgets/desk/desk_shell.dart';
import 'package:stock_management/widgets/desk/record_pane.dart';
import 'package:stock_management/widgets/desk/typed_guard.dart';
import 'package:stock_management/widgets/floating_bottom_nav.dart'
    show FloatingNavTabKind;
import 'package:stock_management/widgets/page_scaffold.dart';
import 'package:stock_management/widgets/records.dart';
import 'package:stock_management/widgets/success_overlay.dart';

import '../helpers/firebase_test_setup.dart';
import '../screens/inside/people_test_app.dart';
import 'package:stock_management/utils/notification_routing.dart';

/// Pages as the app has them, small enough to see what the shell does to them.
class _App extends StatefulWidget {
  const _App();

  @override
  State<_App> createState() => _AppState();
}

final _pages = GlobalKey<NavigatorState>();
final _tabs = <FloatingNavTabKind>[];
int _saved = 0;
Object? _answer;

class _AppState extends State<_App> {
  @override
  Widget build(BuildContext context) => MaterialApp(
    navigatorKey: _pages,
    theme: AppTheme.lightTheme,
    navigatorObservers: [DeskNav.instance.observer],
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(disableAnimations: true),
      child: DeskShell(navigatorKey: _pages, child: child!),
    ),
    onGenerateRoute: _route,
  );

  static Route<dynamic>? _route(RouteSettings settings) =>
      PageRouteBuilder<dynamic>(
        settings: settings,
        pageBuilder: (_, _, _) => RecordPaneHost(
          routeFor: _route,
          wholePage: (route) => route == AppRoutes.createInvoice,
          child: switch (settings.name) {
            '/' => const _Home(),
            AppRoutes.customers => const _List(),
            '/opens' => const _List(opensFirst: true, offers: _isNotBina),
            '/away' => const _List(opensFirst: true),
            AppRoutes.customerDetail => _Record('${settings.arguments}'),
            AppRoutes.addCustomer => const _HalfTyped(),
            AppRoutes.expenseEditor => TypedGuard(
              child: _Plain(settings.name!),
            ),
            _ => _Plain(settings.name!),
          },
        ),
      );
}

class _Home extends StatefulWidget {
  const _Home();

  @override
  State<_Home> createState() => _HomeState();
}

class _HomeState extends State<_Home> {
  @override
  void initState() {
    super.initState();
    DeskNav.instance.enterShop(this, FloatingNavTabKind.home, _tabs.add);
  }

  @override
  void dispose() {
    DeskNav.instance.leaveShop(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Text(
      'home, menu ${Desk.hasMenu(context)}, '
      '${MediaQuery.sizeOf(context).width.round()} wide',
    ),
  );
}

class _Plain extends StatelessWidget {
  const _Plain(this.route);

  final String route;

  @override
  Widget build(BuildContext context) => PageScaffold(
    appBar: AppBar(title: Text('page $route')),
    floatingActionButton: FloatingActionButton(
      tooltip: 'Start a count',
      onPressed: () => _saved += 10,
      child: const Icon(Icons.add),
    ),
    body: Column(
      children: [
        const TextField(key: Key('field')),
        TextButton(
          onPressed: () => Navigator.pushNamed(context, '/deeper'),
          child: const Text('deeper'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context, 'the answer'),
          child: const Text('answer'),
        ),
        ShimmerButton(label: 'Save', onPressed: () => _saved++),
      ],
    ),
  );
}

bool _isNotBina((String, String, int) p) => p.$1 != 'b';

class _List extends StatelessWidget {
  const _List({this.opensFirst = false, this.offers});

  /// A list that opens a record by itself. In it Bina is like a bill that is still
  /// being written: she opens somewhere else.
  final bool opensFirst;
  final bool Function((String, String, int))? offers;

  static const _people = [
    ('b', 'Bina', 20),
    ('a', 'Asha', 5),
    ('c', 'Chetan', 90),
  ];

  void _open(BuildContext context, (String, String, int) p) =>
      opensFirst && !_isNotBina(p)
      ? Navigator.pushNamed(context, '/elsewhere')
      : openRecord(
          context,
          AppRoutes.customerDetail,
          arguments: p.$2,
          id: p.$1,
        );

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Records<(String, String, int)>(
      head: const TextField(key: Key('find')),
      records: _people,
      idOf: (p) => p.$1,
      opensFirst: opensFirst,
      offers: offers,
      onOpen: (p) => _open(context, p),
      card: (context, p) =>
          ListTile(title: Text('card ${p.$2}'), onTap: () => _open(context, p)),
      columns: [
        RecordColumn('Name', by: (p) => p.$2, cell: (_, p) => NameCell(p.$2)),
        RecordColumn(
          'Phone',
          width: 100,
          from: 900,
          cell: (_, p) => const TextCell('98111'),
        ),
        RecordColumn(
          'Bought',
          width: 100,
          end: true,
          by: (p) => p.$3,
          cell: (_, p) => FigureCell('${p.$3}'),
        ),
      ],
    ),
  );
}

class _Record extends StatelessWidget {
  const _Record(this.name);

  final String name;

  @override
  Widget build(BuildContext context) => PageScaffold(
    appBar: AppBar(title: Text('record $name')),
    body: Column(
      children: [
        TextButton(
          onPressed: () => Navigator.pushNamed(context, '/deeper'),
          child: const Text('its bills'),
        ),
        TextButton(
          onPressed: () => Navigator.pushNamed(context, AppRoutes.addCustomer),
          child: const Text('change it'),
        ),
        const TextField(key: Key('note')),
        ShimmerButton(label: 'Pay', onPressed: () => _saved += 100),
        PopupMenuButton<int>(
          tooltip: 'More',
          itemBuilder: (_) => const [
            PopupMenuItem(value: 1, child: Text('Print')),
          ],
        ),
        TextButton(
          onPressed: () =>
              showSuccessOverlay(context, message: 'Saved', popAfter: false),
          child: const Text('tick'),
        ),
        TextButton(
          onPressed: () async => _answer = await Navigator.pushNamed(
            context,
            AppRoutes.createInvoice,
          ),
          child: const Text('new bill'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('delete'),
        ),
      ],
    ),
  );
}

/// Asks before it is left.
class _HalfTyped extends StatelessWidget {
  const _HalfTyped();

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    onPopInvokedWithResult: (popped, _) async {
      if (popped) return;
      final leave = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          content: const Text('Leave?'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Stay'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Leave'),
            ),
          ],
        ),
      );
      if ((leave ?? false) && context.mounted) Navigator.pop(context);
    },
    child: const Scaffold(body: Text('half typed')),
  );
}

Future<void> _show(WidgetTester tester, {double width = 1440}) async {
  _tabs.clear();
  _saved = 0;
  _answer = null;
  await PeopleShop().show(
    tester,
    const SizedBox(),
    // The app itself, and not a page in another one: its questions lie over
    // everything, a pane too.
    app: const _App(),
    width: width,
    height: 900,
  );
}

Finder _inMenu(String words) =>
    find.descendant(of: find.byType(DeskMenuBar), matching: find.text(words));

Future<void> _tap(WidgetTester tester, Finder what) async {
  await tester.tap(what);
  await tester.pumpAndSettle();
}

/// Presses a line of the menu. Its group is unfolded first when it is closed.
Future<void> _line(WidgetTester tester, String group, String words) async {
  if (_inMenu(words).evaluate().isEmpty) await _tap(tester, _inMenu(group));
  await _tap(tester, _inMenu(words));
}

Future<void> _key(
  WidgetTester tester,
  LogicalKeyboardKey key, [
  String? letter,
]) async {
  await tester.sendKeyEvent(key, character: letter);
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(setupFirebaseForTests);

  testWidgets('the menu is there on a computer, and the page knows its room', (
    tester,
  ) async {
    await _show(tester);
    expect(find.byType(DeskMenuBar), findsOneWidget);
    expect(find.text('home, menu true, 1216 wide'), findsOneWidget);
    expect(_inMenu('Customers'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('on a tablet there is none', (tester) async {
    await _show(tester, width: 1000);
    expect(find.byType(DeskMenuBar), findsNothing);
    expect(find.text('home, menu false, 1000 wide'), findsOneWidget);
  });

  testWidgets('on a small laptop it has pictures that fold out', (
    tester,
  ) async {
    await _show(tester, width: 1200);
    expect(find.text('home, menu true, 1132 wide'), findsOneWidget);
    expect(_inMenu('Customers'), findsNothing);
    await _tap(tester, find.byTooltip('Sell'));
    await _tap(tester, find.widgetWithText(MenuItemButton, 'Customers'));
    expect(DeskNav.instance.page, AppRoutes.customers);
  });

  testWidgets('it stays on every page and goes straight from one to another', (
    tester,
  ) async {
    await _show(tester);
    await _line(tester, 'Sell', 'Customers');
    expect(find.byType(_List), findsOneWidget);
    await _line(tester, 'Stock', 'Low stock');
    expect(find.text('page ${AppRoutes.lowStock}'), findsOneWidget);
    expect(find.byType(_List, skipOffstage: false), findsNothing);
    await _tap(tester, _inMenu('Home'));
    expect(_tabs, [FloatingNavTabKind.home]);
    expect(find.byType(_Home), findsOneWidget);
  });

  group('where am I?', () {
    /// The lit lines of the menu that somebody can really see.
    List<String> lit(WidgetTester tester) {
      final menu = tester.getRect(
        find.descendant(
          of: find.byType(DeskMenuBar),
          matching: find.byType(SingleChildScrollView),
        ),
      );
      return [
        for (final e
            in find
                .descendant(
                  of: find.byType(DeskMenuBar),
                  matching: find.byWidgetPredicate(
                    (w) => w is Material && w.color == MenuInk.chosen,
                  ),
                )
                .evaluate())
          if (tester.getRect(find.byWidget(e.widget)) case final box
              when box.top >= menu.top - 1 && box.bottom <= menu.bottom + 1)
            tester
                .widget<Text>(
                  find
                      .descendant(
                        of: find.byWidget(e.widget),
                        matching: find.byType(Text),
                      )
                      .first,
                )
                .data!,
      ];
    }

    // Sell and Stock were both open and filled the menu. Nine pages of the other
    // groups were opened, and no line in view was lit on any of them.
    for (final height in [700.0, 900.0, 1440.0]) {
      testWidgets('the lit line is in view on every page, $height high', (
        tester,
      ) async {
        await _show(tester);
        tester.view.physicalSize = Size(1440, height);
        await tester.pumpAndSettle();
        for (final (_, group, _, ids) in DeskMenu.groupIds) {
          for (final id in ids) {
            final item = FeatureMap.getById(id);
            if (item == null) continue;
            _pages.currentState!.pushNamedAndRemoveUntil(
              item.route,
              (route) => route.isFirst,
            );
            await tester.pumpAndSettle();
            if (_inMenu(item.label).evaluate().isEmpty) continue;
            expect(lit(tester), [item.label], reason: '$group, $id');
          }
        }
      });
    }

    testWidgets('one group is open at a time', (tester) async {
      await _show(tester);
      expect(_inMenu('Customers'), findsOneWidget);
      expect(_inMenu('Low stock'), findsNothing);
      await _tap(tester, _inMenu('Stock'));
      expect(_inMenu('Customers'), findsNothing);
      expect(_inMenu('Low stock'), findsOneWidget);
      // A second click folds it.
      await _tap(tester, _inMenu('Stock'));
      expect(_inMenu('Low stock'), findsNothing);
    });

    testWidgets('a folded group is lit while the page is in it', (
      tester,
    ) async {
      await _show(tester);
      await _tap(tester, _inMenu('Customers'));
      expect(lit(tester), ['Customers']);
      await _tap(tester, _inMenu('Buy'));
      expect(lit(tester), ['Sell']);
    });

    testWidgets('the edge fades where the menu goes on', (tester) async {
      double shown(String key) =>
          tester.widget<AnimatedOpacity>(find.byKey(ValueKey(key))).opacity;
      await _show(tester);
      tester.view.physicalSize = const Size(1440, 700);
      await tester.pumpAndSettle();
      expect(shown('more-below'), 1);
      expect(shown('more-above'), 0);
      await tester.drag(_inMenu('Customers'), const Offset(0, -2000));
      await tester.pumpAndSettle();
      expect(shown('more-below'), 0);
      expect(shown('more-above'), 1);
    });
  });

  testWidgets('a page with something half typed asks first', (tester) async {
    await _show(tester);
    _pages.currentState!.pushNamed(AppRoutes.addCustomer);
    await tester.pumpAndSettle();
    await _line(tester, 'Stock', 'Low stock');
    expect(find.text('Leave?'), findsOneWidget);
    // The menu is behind the question. A click on it only closes that.
    await _tap(tester, find.text('Stay'));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('half typed'), findsOneWidget);

    await _line(tester, 'Stock', 'Low stock');
    await _tap(tester, find.text('Leave'));
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text('page ${AppRoutes.lowStock}'), findsOneWidget);
  });

  testWidgets('a record opens beside its list, and the arrows go on', (
    tester,
  ) async {
    await _show(tester);
    await _line(tester, 'Sell', 'Customers');
    await _tap(tester, find.text('Asha'));
    expect(find.text('record Asha'), findsOneWidget);
    expect(find.text('Chetan'), findsOneWidget);
    await _key(tester, LogicalKeyboardKey.arrowDown);
    expect(find.text('record Chetan'), findsOneWidget);
    // It was the last one.
    await _key(tester, LogicalKeyboardKey.arrowDown);
    expect(find.text('record Chetan'), findsOneWidget);
    await _key(tester, LogicalKeyboardKey.arrowUp);
    await _key(tester, LogicalKeyboardKey.arrowUp);
    expect(find.text('record Bina'), findsOneWidget);
    await _key(tester, LogicalKeyboardKey.escape);
    expect(find.text('record Bina'), findsNothing);
    expect(find.byType(_List), findsOneWidget);
  });

  testWidgets('what the record opens stays beside the list', (tester) async {
    await _show(tester);
    await _line(tester, 'Sell', 'Customers');
    await _tap(tester, find.text('Asha'));
    await _tap(tester, find.text('its bills'));
    expect(find.text('page /deeper'), findsOneWidget);
    expect(find.text('Bina'), findsOneWidget);
    await _tap(tester, find.byType(BackButton));
    expect(find.text('record Asha'), findsOneWidget);
    // One that closes itself, after it was deleted, takes the pane along.
    await _tap(tester, find.text('delete'));
    expect(find.text('record Asha'), findsNothing);
    expect(find.byType(_List), findsOneWidget);
  });

  testWidgets('something half typed beside a list asks too', (tester) async {
    await _show(tester);
    await _line(tester, 'Sell', 'Customers');
    await _tap(tester, find.text('Asha'));
    await _tap(tester, find.text('change it'));
    // Another record: not before the question is answered.
    await _tap(tester, find.text('Chetan'));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Leave?'), findsOneWidget);
    await _tap(tester, find.text('Stay'));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('half typed'), findsOneWidget);

    // Another page altogether.
    await _line(tester, 'Stock', 'Low stock');
    await tester.pump(const Duration(seconds: 1));
    await _tap(tester, find.text('Leave'));
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text('page ${AppRoutes.lowStock}'), findsOneWidget);
  });

  group('on a big screen a list opens its first record by itself', () {
    Future<void> open(WidgetTester tester, String page) async {
      await _show(tester, width: 1920);
      unawaited(_pages.currentState!.pushNamed(page));
      await tester.pumpAndSettle();
    }

    testWidgets('beside it, and the way back leaves the page', (tester) async {
      await open(tester, '/opens');
      // The first is Bina, and she would open somewhere else.
      expect(find.text('record Asha'), findsOneWidget);
      expect(find.text('Chetan'), findsOneWidget);
      expect(find.text('page /elsewhere'), findsNothing);
      await _pages.currentState!.maybePop();
      await tester.pumpAndSettle();
      expect(find.text('Chetan'), findsNothing);
      // On a laptop there is no room to give away.
      await _show(tester);
      unawaited(_pages.currentState!.pushNamed('/opens'));
      await tester.pumpAndSettle();
      expect(find.text('Chetan'), findsOneWidget);
      expect(find.text('record Asha'), findsNothing);
    });

    testWidgets('what is typed in it is not lost without a question', (
      tester,
    ) async {
      await open(tester, '/opens');
      await _tap(tester, find.text('change it'));
      expect(find.text('half typed'), findsOneWidget);
      await _pages.currentState!.maybePop();
      await tester.pumpAndSettle();
      expect(find.text('Leave?'), findsOneWidget);
      await _tap(tester, find.text('Stay'));
      expect(find.text('half typed'), findsOneWidget);
      expect(find.text('Chetan'), findsOneWidget);
    });

    testWidgets('once, and nobody is taken away from the list again', (
      tester,
    ) async {
      await open(tester, '/away');
      expect(find.text('page /elsewhere'), findsOneWidget);
      _pages.currentState!.pop();
      await tester.pumpAndSettle();
      expect(find.text('page /elsewhere'), findsNothing);
      // The list draws itself anew with every bill that comes in.
      await _tap(tester, find.text('Bought'));
      expect(find.text('page /elsewhere'), findsNothing);
      expect(find.textContaining('record '), findsNothing);
      expect(find.text('Chetan'), findsOneWidget);
    });
  });

  testWidgets('a real form beside a list asks its real question', (
    tester,
  ) async {
    await _show(tester);
    await _line(tester, 'Sell', 'Customers');
    await _tap(tester, find.text('Asha'));
    Navigator.of(
      tester.element(find.text('record Asha')),
    ).pushNamed(AppRoutes.expenseEditor);
    await tester.pumpAndSettle();
    await _tap(tester, find.byKey(const Key('field')));
    await _key(tester, LogicalKeyboardKey.keyA, 'a');
    await _tap(tester, find.text('Chetan'));
    expect(find.text('Leave without saving?'), findsOneWidget);
    await _tap(tester, find.text('Cancel'));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('page ${AppRoutes.expenseEditor}'), findsOneWidget);
    await _tap(tester, find.text('Chetan'));
    await _tap(tester, find.text('Leave'));
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text('record Chetan'), findsOneWidget);
  });

  testWidgets('a page too wide for that gets the whole page, and answers', (
    tester,
  ) async {
    await _show(tester);
    await _line(tester, 'Sell', 'Customers');
    await _tap(tester, find.text('Asha'));
    await _tap(tester, find.text('new bill'));
    expect(find.text('page ${AppRoutes.createInvoice}'), findsOneWidget);
    expect(find.byType(_List), findsNothing);
    await _tap(tester, find.text('answer'));
    expect(_answer, 'the answer');
    expect(find.text('record Asha'), findsOneWidget);
  });

  testWidgets('where there is no room for two it opens over the list', (
    tester,
  ) async {
    await _show(tester, width: 820);
    _pages.currentState!.pushNamed(AppRoutes.customers);
    await tester.pumpAndSettle();
    await _tap(tester, find.text('card Asha'));
    expect(find.text('record Asha'), findsOneWidget);
    expect(find.byType(_List), findsNothing);
  });

  testWidgets('a click on a heading sorts, the third gives the order back', (
    tester,
  ) async {
    await _show(tester);
    await _line(tester, 'Sell', 'Customers');
    List<String> names() => [
      for (final e in find.byType(NameCell).evaluate())
        (e.widget as NameCell).name,
    ];
    expect(names(), ['Bina', 'Asha', 'Chetan']);
    expect(find.text('Phone'), findsOneWidget);
    await _tap(tester, find.text('Name'));
    expect(names(), ['Asha', 'Bina', 'Chetan']);
    await _tap(tester, find.text('Bought'));
    expect(names(), ['Chetan', 'Bina', 'Asha']);
    await _tap(tester, find.text('Bought'));
    expect(names(), ['Asha', 'Bina', 'Chetan']);
    await _tap(tester, find.text('Bought'));
    expect(names(), ['Bina', 'Asha', 'Chetan']);
    // Beside a record there is no room for the phone number.
    await _tap(tester, find.text('Bina'));
    expect(find.text('Phone'), findsNothing);
    expect(find.text('Bought'), findsOneWidget);
  });

  testWidgets('keys: new, search, and the marigold button', (tester) async {
    await _show(tester);
    await _key(tester, LogicalKeyboardKey.keyN, 'n');
    expect(find.text('Make something new'), findsOneWidget);
    await _key(tester, LogicalKeyboardKey.keyP, 'p');
    expect(find.text('page ${AppRoutes.addProduct}'), findsOneWidget);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await _key(tester, LogicalKeyboardKey.enter);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    expect(_saved, 1);

    // Somebody who types gets the letter.
    await _tap(tester, find.byKey(const Key('field')));
    await _key(tester, LogicalKeyboardKey.keyN, 'n');
    expect(find.text('Make something new'), findsNothing);
    await _key(tester, LogicalKeyboardKey.slash, '/');
    expect(DeskNav.instance.page, AppRoutes.addProduct);

    FocusManager.instance.primaryFocus!.unfocus();
    await tester.pumpAndSettle();
    await _key(tester, LogicalKeyboardKey.slash, '/');
    expect(DeskNav.instance.page, AppRoutes.globalSearch);
  });

  testWidgets('without room for two the record lies over its list, and keeps '
      'what was typed', (tester) async {
    await _show(tester);
    await _line(tester, 'Sell', 'Customers');
    await _tap(tester, find.text('Asha'));
    await tester.enterText(find.byKey(const Key('note')), 'pays on the 5th');
    tester.view.physicalSize = const Size(1000, 900);
    await tester.pumpAndSettle();
    expect(find.text('pays on the 5th'), findsOneWidget);
    expect(find.byType(_List), findsNothing);
    tester.view.physicalSize = const Size(1440, 900);
    await tester.pumpAndSettle();
    expect(find.text('pays on the 5th'), findsOneWidget);
    expect(find.byType(_List), findsOneWidget);
    // Closed over the list, the list is there again.
    tester.view.physicalSize = const Size(1000, 900);
    await tester.pumpAndSettle();
    await _tap(tester, find.byType(BackButton));
    expect(find.byType(_List), findsOneWidget);
    expect(find.text('record Asha'), findsNothing);
  });

  testWidgets('a double click opens a record, and does not close it', (
    tester,
  ) async {
    await _show(tester);
    await _line(tester, 'Sell', 'Customers');
    await tester.tap(find.text('Asha'));
    await tester.pump(const Duration(milliseconds: 80));
    await tester.tap(find.text('Asha').first);
    await tester.pumpAndSettle();
    expect(find.text('record Asha'), findsOneWidget);
  });

  testWidgets(
    '"New bill" on the home screen of the phone: one counter, not two',
    (tester) async {
      await _show(tester);
      Future<void> newBill() async {
        unawaited(
          NotificationRouting.open(
            _pages.currentContext!,
            entityType: 'new_bill',
            entityId: '',
          ),
        );
        await tester.pumpAndSettle();
      }

      final counter = find.text(
        'page ${AppRoutes.fastPos}',
        skipOffstage: false,
      );
      await newBill();
      expect(counter, findsOneWidget);
      // Tapped again while it is open, and from a page over it, with a menu open.
      await newBill();
      expect(counter, findsOneWidget);
      await _tap(tester, find.text('deeper'));
      unawaited(
        showDialog<void>(
          context: _pages.currentContext!,
          builder: (_) => const Text('a question'),
        ),
      );
      await tester.pumpAndSettle();
      await newBill();
      expect(find.text('a question'), findsNothing);
      expect(counter, findsOneWidget);
      _pages.currentState!.pop();
      await tester.pumpAndSettle();
      expect(find.textContaining('home, menu'), findsOneWidget);
    },
  );

  testWidgets('a double click in the menu stays on that page', (tester) async {
    await _show(tester);
    await tester.tap(_inMenu('Alerts'));
    await tester.pump(const Duration(milliseconds: 80));
    await tester.tap(_inMenu('Alerts'));
    await tester.pumpAndSettle();
    expect(DeskNav.instance.page, AppRoutes.notifications);
  });

  Future<void> save(WidgetTester tester) async {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await _key(tester, LogicalKeyboardKey.enter);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  }

  testWidgets('Ctrl+Enter is for the page that is typed in', (tester) async {
    await _show(tester);
    await _line(tester, 'Sell', 'Customers');
    await _tap(tester, find.text('Asha'));
    // Somebody looks for another one in the list. The button of the record is
    // not meant.
    await _tap(tester, find.byKey(const Key('find')));
    await save(tester);
    expect(_saved, 0);
    await _tap(tester, find.byKey(const Key('note')));
    await save(tester);
    expect(_saved, 100);
  });

  testWidgets('Ctrl+Enter does not save again while the tick shows', (
    tester,
  ) async {
    await _show(tester);
    await _line(tester, 'Sell', 'Customers');
    await _tap(tester, find.text('Asha'));
    await _tap(tester, find.byKey(const Key('note')));
    await tester.tap(find.text('tick'));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(_saved, 0);
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    await _tap(tester, find.byKey(const Key('note')));
    await save(tester);
    expect(_saved, 100);
  });

  testWidgets('Esc closes a small menu first, and then goes back a page', (
    tester,
  ) async {
    await _show(tester);
    await _line(tester, 'Sell', 'Customers');
    await _tap(tester, find.text('Asha'));
    await _tap(tester, find.byTooltip('More'));
    await _key(tester, LogicalKeyboardKey.arrowDown);
    expect(find.text('record Asha'), findsOneWidget);
    await _key(tester, LogicalKeyboardKey.escape);
    expect(find.text('Print'), findsNothing);
    expect(find.text('record Asha'), findsOneWidget);
    await _tap(tester, find.text('its bills'));
    await _key(tester, LogicalKeyboardKey.escape);
    expect(find.text('record Asha'), findsOneWidget);
    await _key(tester, LogicalKeyboardKey.escape);
    expect(find.text('record Asha'), findsNothing);
  });

  testWidgets('a form that was typed in asks before the menu takes it away', (
    tester,
  ) async {
    await _show(tester);
    // Only looked at: no question.
    _pages.currentState!.pushNamed(AppRoutes.expenseEditor);
    await tester.pumpAndSettle();
    await _line(tester, 'Stock', 'Low stock');
    expect(find.text('page ${AppRoutes.lowStock}'), findsOneWidget);

    _pages.currentState!.pushNamed(AppRoutes.expenseEditor);
    await tester.pumpAndSettle();
    await _tap(tester, find.byKey(const Key('field')));
    await _key(tester, LogicalKeyboardKey.keyA, 'a');
    final route = ModalRoute.of(tester.element(find.byKey(const Key('field'))));
    expect(route!.popDisposition, RoutePopDisposition.doNotPop);
    // Saving closes the page by itself, and nobody is asked.
    await _tap(tester, find.text('answer'));
    expect(find.text('page ${AppRoutes.lowStock}'), findsOneWidget);
  });

  testWidgets('Nova beside a page: what she opens opens there, she stays, and '
      'when she has gone pages open as before', (tester) async {
    await _show(tester);
    DeskNav.instance.showNova(
      fresh: false,
      (context) => Scaffold(
        body: Column(
          children: [
            const TextField(key: Key('to nova')),
            TextButton(
              onPressed: () => Navigator.pushNamed(context, '/deeper'),
              child: const Text('open it for me'),
            ),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('home, menu true, 972 wide'), findsOneWidget);
    await _tap(tester, find.text('open it for me'));
    expect(find.text('page /deeper'), findsOneWidget);
    // Nothing lies over her.
    await tester.enterText(find.byKey(const Key('to nova')), 'thanks');
    await _tap(tester, find.text('open it for me'));
    expect(find.text('thanks'), findsOneWidget);

    // Asked something while a bill is open: Ctrl+Enter is not for the bill.
    await _tap(tester, find.byKey(const Key('to nova')));
    await save(tester);
    expect(_saved, 0);

    // In a small window she waits with what was said.
    tester.view.physicalSize = const Size(1200, 900);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('to nova')), findsNothing);
    tester.view.physicalSize = const Size(1440, 900);
    await tester.pumpAndSettle();
    expect(find.text('thanks'), findsOneWidget);

    DeskNav.instance.hideNova();
    await tester.pumpAndSettle();
    await _line(tester, 'Sell', 'Customers');
    await _line(tester, 'Stock', 'Low stock');
    expect(find.text('page ${AppRoutes.lowStock}'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the head of a page: no arrow from the menu, a button that says '
      'what it makes', (tester) async {
    await _show(tester);
    await _line(tester, 'Stock', 'Low stock');
    expect(find.byType(BackButton), findsNothing);
    // Only a plus on a phone.
    await _tap(tester, find.widgetWithText(FilledButton, 'Start a count'));
    expect(_saved, 10);
    await _tap(tester, find.text('deeper'));
    expect(find.byType(BackButton), findsOneWidget);
    await _tap(tester, find.byType(BackButton));
    expect(find.text('page ${AppRoutes.lowStock}'), findsOneWidget);
  });
}
