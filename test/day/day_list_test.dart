import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stock_management/config/permissions.dart';
import 'package:stock_management/config/routes.dart';
import 'package:stock_management/models/company_plan_model.dart';
import 'package:stock_management/models/day_closing_model.dart';
import 'package:stock_management/models/goods_draft.dart';
import 'package:stock_management/models/goods_in.dart';
import 'package:stock_management/models/invoice_model.dart';
import 'package:stock_management/models/khata_model.dart';
import 'package:stock_management/models/product_model.dart';
import 'package:stock_management/models/purchase_order_model.dart';
import 'package:stock_management/models/register_session_model.dart';
import 'package:stock_management/models/stock_hold_model.dart';
import 'package:stock_management/models/stock_transaction_model.dart';
import 'package:stock_management/models/transfer_order_model.dart';
import 'package:stock_management/providers/pos_sync_provider.dart';
import 'package:stock_management/screens/day/widgets/shop_front.dart';
import 'package:stock_management/screens/home/day_list_card.dart';
import 'package:stock_management/screens/home/today_card.dart';
import 'package:stock_management/services/bring_list.dart';
import 'package:stock_management/services/day_list.dart';
import 'package:stock_management/services/goods_to_do.dart';
import 'package:stock_management/utils/khata.dart';

import '../helpers/firebase_test_setup.dart';
import '../helpers/screen_shots.dart';
import 'day_test_app.dart';

final _morning = DateTime(2026, 12, 25, 9, 15);
DateTime _day(int ago) => DateTime(2026, 12, 25 - ago);

InvoiceModel _owes(
  String who,
  double sum, {
  int madeAgo = 10,
  int? payAgo,
  InvoiceType type = InvoiceType.sales,
}) => DayShop.bill(
  '$who-$sum',
  sum,
  on: DayShop.at(12, 0, madeAgo),
  ways: const {},
  customer: who,
  payBy: payAgo == null ? null : _day(payAgo),
  type: type,
);

PurchaseOrderModel _order(
  String id, {
  int ago = 0,
  POStatus status = POStatus.sent,
}) => PurchaseOrderModel(
  id: id,
  vendorId: 'v',
  vendorName: 'Gupta Traders',
  status: status,
  expectedDate: _day(ago),
  createdAt: _day(20),
  updatedAt: _day(20),
);

void main() {
  setUpAll(() async {
    await setupFirebaseForTests();
    await loadAppFonts();
  });

  group('who pays', () {
    List<String> say(List<InvoiceModel> bills, [List<KhataModel>? khatas]) => [
      for (final task in whoPaysToday(
        OweBook.of(bills: bills, khatas: khatas ?? const [], now: _morning),
        now: _morning,
        symbol: '₹',
      ))
        task.text,
    ];

    test('those who said today, whose day it is, and those who are late', () {
      expect(
        say(
          [
            _owes('Late', 300, payAgo: 3),
            _owes('Day', 200, payAgo: 0),
            _owes('Said', 450),
            _owes('Old', 999, madeAgo: 60),
            _owes('Later', 100, payAgo: -2),
          ],
          [KhataModel(partyId: 'Said', promisedOn: _day(0))],
        ),
        [
          'Said said they pay today, ₹450',
          'Today is the day for Day to pay ₹200',
          'Late has ₹300 left to pay, 3 days late',
        ],
      );
    });

    test('a day they named counts, before it and after it', () {
      expect(
        say(
          [
            _owes('Missed', 120.25, payAgo: 3),
            _owes('Coming', 300, payAgo: 9),
            _owes('Asked', 80, payAgo: 5),
          ],
          [
            KhataModel(partyId: 'Missed', promisedOn: _day(1)),
            KhataModel(partyId: 'Coming', promisedOn: _day(-2)),
            // Reminded again since the day went by.
            KhataModel(partyId: 'Asked', promisedOn: _day(2), askedAt: _day(1)),
          ],
        ),
        ['Missed said they would pay yesterday, ₹120.25'],
      );
    });

    test('whoever was asked yesterday is left in peace', () {
      final bill = _owes('Ramesh', 300, payAgo: 3);
      expect(
        say([bill], [KhataModel(partyId: 'Ramesh', askedAt: _day(1))]),
        isEmpty,
      );
      expect(
        say([bill], [KhataModel(partyId: 'Ramesh', askedAt: _day(4))]),
        hasLength(1),
      );
    });
  });

  test('whom to pay: only bills with a day that has come', () {
    final tasks = whomToPay(
      [
        _owes('Sharma Oil', 5000, payAgo: 0, type: InvoiceType.purchase),
        _owes('Gupta', 700, payAgo: 2, type: InvoiceType.purchase),
        _owes('Later', 100, payAgo: -1, type: InvoiceType.purchase),
        _owes('No day', 100, type: InvoiceType.purchase),
        _owes('Customer', 100, payAgo: 2),
      ],
      now: _morning,
      symbol: '₹',
    );
    expect(tasks.map((t) => t.text), [
      'Pay Gupta ₹700, 2 days late',
      'Pay Sharma Oil ₹5,000, today is the day',
    ]);
    expect(tasks.first.deed, DayDeed.paid);
  });

  test('goods that come', () {
    final tasks = goodsToCome([
      _order('today'),
      _order('yesterday', ago: 1),
      _order('monday', ago: 4, status: POStatus.partial),
      _order('tomorrow', ago: -1),
      _order('forgotten', ago: 30),
      _order('draft', status: POStatus.draft),
      _order('here', status: POStatus.received),
    ], now: _morning);
    expect(tasks.map((t) => t.text), [
      'Goods from Gupta Traders come today',
      'Goods from Gupta Traders should have come yesterday',
      'Goods from Gupta Traders should have come on Monday',
    ]);
  });

  test('notes that ran low are asked for on the next mornings', () {
    List<DayTask> after(int ago, List<int> bring) => notesForToday(
      DayClosing(day: _day(ago), closedAt: _day(ago), bring: bring),
      now: _morning,
      symbol: '₹',
    );
    expect(after(1, [10, 20]).single.text, 'Bring ₹10 and ₹20 notes');
    expect(after(3, [50]).single.text, 'Bring ₹50 notes');
    expect(after(0, [10]), isEmpty);
    expect(after(9, [10]), isEmpty);
    expect(after(1, []), isEmpty);
    expect(notesForToday(null, now: _morning, symbol: '₹'), isEmpty);
  });

  test('a drawer that nobody closed', () {
    final tasks = drawersLeftOpen([
      (id: 'a', counter: 'Main', opened: DayShop.at(9, 0, 3), by: 'u1'),
      (id: 'b', counter: 'Counter 2', opened: DayShop.at(9), by: 'u2'),
    ], now: _morning);
    expect(tasks.single.text, 'The drawer at Main is open since Tuesday');
  });

  group('the list', () {
    DayTask task(String id) =>
        DayTask(id: id, about: DayAbout.goods, text: id, button: 'Open');

    test('has the first of each part before the second of one, and five', () {
      final list = dayList([
        [task('a1'), task('a2'), task('a3'), task('a4')],
        const [],
        [task('b1'), task('b2')],
        [task('c1'), task('a1')],
      ]);
      expect(list.map((t) => t.id), ['a1', 'b1', 'c1', 'a2', 'b2']);
    });

    test('takes the words of another part of the shop as they are', () {
      final tasks = fromPart('parcel', [
        (words: 'A parcel from Godown is here', route: '/p', arguments: 'p1'),
        (words: '3 more', route: '/p', arguments: null),
      ]);
      expect(tasks.map((t) => (t.id, t.text, t.route)), [
        ('parcel-p1', 'A parcel from Godown is here', '/p'),
        ('parcel-3 more', '3 more', '/p'),
      ]);
    });

    test('forgets a line until tomorrow, and for a week the second time', () {
      var aside = const SetAside().withOne('x', _morning);
      final next = _morning.add(const Duration(days: 1));
      expect(aside.hides('x', _morning), isTrue);
      expect(aside.hides('y', _morning), isFalse);
      expect(aside.hides('x', next), isFalse);
      aside = SetAside.fromTexts(aside.withOne('x', next).toTexts());
      expect(aside.hides('x', next.add(const Duration(days: 6))), isTrue);
      expect(aside.hides('x', next.add(const Duration(days: 7))), isFalse);
      // A line with a stroke in its name comes back whole.
      final odd = SetAside.fromTexts(
        const SetAside().withOne('get-a|b', _morning).toTexts(),
      );
      expect(odd.hides('get-a|b', _morning), isTrue);
      expect(SetAside.fromTexts(['nonsense', 'a|b|c']).toTexts(), isEmpty);
    });
  });

  test('a delivery that is not finished is on the list of the morning', () {
    final lines = deliveriesToDo(
      goodsToDo(
        drafts: [
          GoodsDraft(
            id: 'd1',
            startedAt: _morning,
            vendorId: 'v1',
            vendorName: 'Gupta Traders',
            lines: const [
              DraftLine(
                id: 'l1',
                productId: 'tea',
                name: 'Tea',
                paid: Count(loose: 12),
              ),
            ],
          ),
        ],
      ),
    );
    expect(lines.single.text, 'Gupta Traders, 1 thing. Not in stock yet');
    expect(lines.single.button, 'Go on');
    expect(lines.single.route, AppRoutes.goodsIn);
    expect(lines.single.id, 'delivery-d1');
    expect((lines.single.arguments! as GoodsInStart).draftId, 'd1');
  });

  group('on Home', () {
    const card = Scaffold(body: SingleChildScrollView(child: DayListCard()));
    DayShop shop() => DayShop()
      ..bills = [
        _owes('Ramesh', 450, payAgo: 3),
        _owes('Sharma Oil', 5000, payAgo: 0, type: InvoiceType.purchase),
      ]
      ..toCome = [_order('today')]
      ..shifts = [
        RegisterSessionModel(
          id: 's',
          registerName: 'Main',
          openedAt: DayShop.at(9, 0, 3),
        ),
      ]
      ..closings = [
        DayClosing(day: _day(1), closedAt: _day(1), bring: const [10]),
      ];

    testWidgets('three lines and the rest with a tap; one set aside is gone, '
        'and stays gone', (tester) async {
      final day = shop();
      await day.show(tester, card, now: _morning);
      await tester.pumpAndSettle();
      expect(find.text('Not today'), findsNWidgets(3));
      await tester.tap(find.text('2 more'));
      await tester.pumpAndSettle();
      expect(find.text('Bring ₹10 notes'), findsOneWidget);
      expect(find.textContaining('Pay Sharma Oil'), findsOneWidget);

      await tester.tap(find.text('Done'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('Bring ₹10 notes'), findsNothing);
      final kept = (await SharedPreferences.getInstance()).getStringList(
        'day_list_c1',
      );
      expect(kept!.single, startsWith('notes-2026-12-24|1|'));
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(find.text('Bring ₹10 notes'), findsOneWidget);
    });

    testWidgets('the button opens what it is about', (tester) async {
      final day = shop()..bills = [_owes('x', 1)];
      await day.show(tester, card, now: _morning);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(day.opened.single, (AppRoutes.purchaseOrderDetail, 'today'));
    });

    testWidgets('what to bring from the godown is on it, in one line', (
      tester,
    ) async {
      ProductModel item(String name) => DayShop.item(
        name,
      ).copyWith(locationQuantities: {'Shop': 1, 'Godown': 90}, quantity: 91);
      DayShop morning() => DayShop()
        ..bills = [DayShop.bill('1', 10, on: _day(3))]
        ..places = ['Shop', 'Godown']
        ..products = [item('Tea'), item('Salt')]
        ..moves = [
          for (var ago = 1; ago < 20; ago++)
            for (final name in ['Tea', 'Salt'])
              StockTransactionModel(
                id: '$name$ago',
                productId: name,
                type: TransactionType.stockOut,
                quantity: 4,
                location: 'Shop',
                userId: 'u',
                date: DayShop.at(12, 0, ago),
              ),
        ];
      const words =
          '2 products are nearly finished in Shop, and Godown has them';
      final day = morning();
      await day.show(tester, card, now: _morning);
      await tester.pumpAndSettle();
      expect(find.text(words), findsOneWidget);
      await tester.tap(find.text('Look'));
      await tester.pumpAndSettle();
      expect(day.opened.single.$1, AppRoutes.bringGoods);
      final start = day.opened.single.$2! as BringStart;
      expect((start.from, start.to), ('Godown', 'Shop'));

      // Not for a shop with one place, nor for somebody who may not move goods.
      await (morning()..places = ['Shop']).show(tester, card, now: _morning);
      await tester.pumpAndSettle();
      expect(find.text(words), findsNothing);
      await morning().show(
        tester,
        card,
        now: _morning,
        as: 'staff',
        without: {AppPermissions.transfer, AppPermissions.createTransferOrders},
      );
      await tester.pumpAndSettle();
      expect(find.text(words), findsNothing);
    });

    testWidgets('a parcel that was not opened yet is on it', (tester) async {
      final parcel = TransferOrderModel(
        id: 'p1',
        fromLocation: 'Godown',
        toLocation: 'Shop',
        status: TransferOrderStatus.dispatched,
        dispatchedAt: _day(1),
        createdAt: _day(1),
        updatedAt: _day(1),
      );
      final day = DayShop()
        ..bills = [DayShop.bill('1', 10, on: _day(3))]
        ..parcels = [parcel];
      await day.show(tester, card, now: _morning);
      await tester.pumpAndSettle();
      expect(
        find.text('A parcel from Godown is not opened yet'),
        findsOneWidget,
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(day.opened.single, (AppRoutes.transferOrderDetail, parcel));
    });

    testWidgets('who comes for what is kept, and money whose goods are gone', (
      tester,
    ) async {
      final day = DayShop()
        ..bills = [DayShop.bill('1', 10, on: _day(3))]
        ..khatas = [
          KhataModel(
            partyId: 'asha',
            partyName: 'Asha',
            kept: 200,
            keptFor: const {'gone': 200},
            changedAt: _day(1),
          ),
        ];
      await day.show(tester, card, now: _morning);
      await tester.pumpAndSettle();
      // While the list of what is kept is not here, every slip would be gone.
      expect(find.textContaining('lies here'), findsNothing);

      day.aside = [
        StockHoldModel(
          id: 's1-0',
          productId: 'tea',
          productName: 'Tea',
          quantity: 2,
          sourceType: StockHoldSourceType.slip,
          sourceId: 's1',
          customerName: 'Sharma ji',
          expiresAt: _day(0),
          createdAt: _day(2),
          updatedAt: _day(2),
        ),
      ];
      await day.show(tester, card, now: _morning);
      await tester.pumpAndSettle();
      expect(
        find.text(
          '₹200 of Asha lies here for goods that are gone. What happens with it?',
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('Open').first);
      await tester.pumpAndSettle();
      expect(day.opened.single, (AppRoutes.nameSlip, 's1'));

      // Money is not for everybody.
      await day.show(tester, card, now: _morning, as: 'staff');
      await tester.pumpAndSettle();
      expect(find.textContaining('last day for Sharma ji'), findsOneWidget);
      expect(find.textContaining('lies here'), findsNothing);
    });

    // Only this phone knows of it, so nobody else will ever ask.
    testWidgets('a bill that the server did not take stands here, also when '
        'the counter is switched off', (tester) async {
      addTearDown(() => PlanCatalog.offFeatures = const {});
      final sold = DayShop.bill('b1', 90, on: DayShop.at(9));
      WaitingSale sale(String error) =>
          WaitingSale(id: 'b1', invoice: sold, reference: 'OFF', error: error);
      final day = shop()..waiting = [sale('')];
      await day.show(tester, card, now: _morning);
      await tester.pumpAndSettle();
      expect(find.textContaining('could not be saved'), findsNothing);
      for (final off in [
        const <String>{},
        {'fastPos'},
      ]) {
        PlanCatalog.offFeatures = off;
        day.waiting = [sale('Not enough in stock.')];
        await day.show(tester, card, now: _morning);
        await tester.pumpAndSettle();
        final line = find.text('A bill from the counter could not be saved');
        expect(line, findsOneWidget, reason: '$off');
        await tester.tap(find.text('Look'));
        await tester.pumpAndSettle();
        expect(day.opened.last.$1, AppRoutes.fastPos);
      }
    });

    testWidgets('what leads to a page that is switched off is not here', (
      tester,
    ) async {
      addTearDown(() => PlanCatalog.offFeatures = const {});
      final day = shop();
      await day.show(tester, card, now: _morning);
      await tester.pumpAndSettle();
      final lines = find.byType(TextButton).evaluate().length;
      PlanCatalog.offFeatures = {'purchaseOrders', 'registerSessions'};
      await day.show(tester, card, now: _morning);
      await tester.pumpAndSettle();
      expect(find.byType(TextButton).evaluate().length, lessThan(lines));
      expect(find.textContaining('Gupta Traders'), findsNothing);
      expect(find.textContaining('Ramesh'), findsOneWidget);
    });

    testWidgets('a helper sees no line about money', (tester) async {
      await shop().show(tester, card, now: _morning, as: 'staff');
      await tester.pumpAndSettle();
      expect(find.textContaining('Ramesh'), findsNothing);
      expect(find.textContaining('Sharma Oil'), findsNothing);
      expect(find.textContaining('₹'), findsNothing);
      expect(find.textContaining('Gupta Traders'), findsOneWidget);
    });

    testWidgets('nothing waiting is a good morning, and a new shop has no '
        'list at all', (tester) async {
      final day = DayShop()..bills = [DayShop.bill('1', 10, on: _day(3))];
      await day.show(tester, card, now: _morning);
      await tester.pumpAndSettle();
      expect(find.text('Nothing is waiting. Have a good day.'), findsOneWidget);
      await DayShop().show(tester, card, now: _morning);
      await tester.pumpAndSettle();
      expect(find.text('For today'), findsNothing);
    });

    testWidgets('the morning begins with what yesterday brought', (
      tester,
    ) async {
      Future<String?> said(List<InvoiceModel> bills, {String? as}) async {
        final day = DayShop()..bills = bills;
        await (as == null
            ? day.show(tester, card, now: _morning)
            : day.show(tester, card, now: _morning, as: as));
        await tester.pumpAndSettle();
        final line = find.byKey(const Key('good-morning'));
        return line.evaluate().isEmpty ? null : tester.widget<Text>(line).data;
      }

      final yesterday = DayShop.bill('1', 9000, on: _day(1), cost: 3165);
      expect(
        await said([yesterday]),
        'Yesterday you kept ₹5,835. Nothing is waiting. Have a good day.',
      );
      // What is earned is not for everybody.
      expect(await said([yesterday], as: 'staff'), isNot(contains('₹')));
      // Without the buying price it would be a guess, and nobody has to begin the
      // day with a loss.
      for (final other in [
        DayShop.bill('1', 9000, on: _day(1)),
        DayShop.bill('1', 9000, on: _day(1), cost: 9500),
      ]) {
        expect(await said([other]), 'Nothing is waiting. Have a good day.');
      }
      // Once something is sold today it has done its work.
      expect(
        await said([yesterday, DayShop.bill('2', 10, on: _morning)]),
        isNull,
      );
    });

    testWidgets('in the evening it makes room for closing the day', (
      tester,
    ) async {
      final day = shop()
        ..bills = [
          ...shop().bills,
          DayShop.bill('now', 10, on: DayShop.at(20)),
        ];
      await day.show(tester, card);
      await tester.pumpAndSettle();
      expect(find.text('For today'), findsNothing);
    });

    testWidgets('fits a small phone with big letters, by night', (
      tester,
    ) async {
      for (final text in [1.3, 2.0]) {
        await shop().show(
          tester,
          card,
          size: const Size(360, 1400),
          text: text,
          dark: true,
          now: _morning,
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }
    });
  });

  group('the shutter on Home', () {
    const card = Scaffold(body: SingleChildScrollView(child: TodayCard()));

    testWidgets('hangs half down until the first bill, and goes up with it', (
      tester,
    ) async {
      final day = DayShop()
        ..bills = [DayShop.bill('1', 500, on: DayShop.at(12, 0, 1))];
      await day.show(tester, card, now: _morning);
      expect(find.byType(ShopFront), findsOneWidget);
      expect(find.text('Yesterday ₹500'), findsOneWidget);
      day.bills = [DayShop.bill('2', 120, on: _morning), ...day.bills];
      day.billing.tell();
      await tester.pump(const Duration(milliseconds: 1600));
      await tester.pumpAndSettle();
      expect(find.byType(ShopFront), findsNothing);
      expect(find.text('Bohni at 9:15 AM'), findsOneWidget);
      day.bills = [DayShop.bill('3', 30, on: _morning), ...day.bills];
      day.billing.tell();
      await tester.pumpAndSettle();
      expect(find.textContaining('Bohni'), findsNothing);
    });

    testWidgets('a helper sees what they sold, and not what the shop did', (
      tester,
    ) async {
      final me = DayShop.person('staff').uid;
      final day = DayShop()
        ..bills = [
          DayShop.bill('1', 9000, on: DayShop.at(10)),
          DayShop.bill('2', 120, on: DayShop.at(11), by: me),
        ];
      await day.show(tester, card, as: 'staff', now: DayShop.at(12));
      expect(find.text('You sold today'), findsOneWidget);
      expect(find.text('₹120'), findsOneWidget);
      expect(find.textContaining('9,120'), findsNothing);
      await day.show(tester, card, as: 'manager', now: DayShop.at(12));
      expect(find.text('₹9,120'), findsOneWidget);
    });
  });
}
