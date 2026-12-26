import 'dart:convert';
import 'dart:io';

import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stock_management/config/feature_access.dart';
import 'package:stock_management/config/feature_map.dart';
import 'package:stock_management/config/feature_visibility.dart';
import 'package:stock_management/config/permissions.dart';
import 'package:stock_management/config/theme.dart';
import 'package:stock_management/models/audit_log_model.dart';
import 'package:stock_management/models/category_model.dart';
import 'package:stock_management/models/chat_message.dart';
import 'package:stock_management/models/customer_model.dart';
import 'package:stock_management/models/expense_model.dart';
import 'package:stock_management/models/invoice_model.dart';
import 'package:stock_management/models/khata_model.dart';
import 'package:stock_management/models/product_model.dart';
import 'package:stock_management/models/vendor_model.dart';
import 'package:stock_management/screens/ai/actions/nova_actions.dart';
import 'package:stock_management/screens/ai/actions/nova_open.dart';
import 'package:stock_management/screens/ai/ai_chat_screen.dart';
import 'package:stock_management/screens/ai/widgets/chat_action_card.dart';
import 'package:stock_management/services/change_book.dart';
import 'package:stock_management/services/database_service.dart';
import 'package:stock_management/services/khata_service.dart';
import 'package:stock_management/services/rag_api_service.dart';

final _day = DateTime(2026, 12, 22);

ProductModel _product(String id, String name, double price) => ProductModel(
  id: id,
  name: name,
  categoryId: 'c1',
  categoryName: 'Snacks',
  quantity: 50,
  sellingPrice: price,
  costPrice: 10,
  preferredVendorId: 'v0',
  preferredVendorName: 'Old Vendor',
  createdAt: _day,
  updatedAt: _day,
  createdBy: 'u',
  createdByName: 'U',
  updatedBy: 'u',
  updatedByName: 'U',
);

/// The khatas of a shop: Sharma Traders owes 13,900.
class _Khata implements KhataService {
  final asked = <TakeMoney>[];
  final takenBack = <String>[];
  KhataException? refuses;

  @override
  Future<ReceiptModel> takeMoney(
    TakeMoney ask, {
    required KhataActor actor,
  }) async {
    if (refuses case final no?) throw no;
    asked.add(ask);
    final amount = ask.ways.fold(0.0, (sum, w) => sum + w.amount);
    return ReceiptModel(
      id: ask.receiptId,
      partyId: ask.party.id,
      partyName: ask.party.name,
      amount: amount,
      ways: ask.ways,
      owedBefore: 13900,
      owedAfter: 13900 - amount,
      date: ask.at,
      createdAt: ask.at,
    );
  }

  @override
  Future<void> takeBack({
    required String receiptId,
    required KhataActor actor,
    bool bounced = false,
    String why = '',
    Iterable<String> laterBillIds = const [],
    Iterable<String> usedIds = const [],
  }) async => takenBack.add(receiptId);

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

/// Records what it is asked to write. Anything not listed here throws, so an
/// action that reaches for an unexpected write fails its test.
class _Db implements DatabaseService {
  final expenses = <ExpenseModel>[];
  final deletedExpenses = <String>[];
  final customers = <CustomerModel>[];
  final credit = <(String, double?, bool?)>[];
  final audit = <AuditLogModel>[];
  final damage = <Map<String, Object?>>[];
  Map<String, ProductModel> products = {
    'p1': _product('p1', 'Parle-G', 85),
    'p2': _product('p2', 'Lays', 20),
  };
  Set<String> goneBills = {};

  @override
  Future<InvoiceModel?> getInvoiceById(String id) async =>
      goneBills.contains(id)
      ? null
      : InvoiceModel(
          id: id,
          invoiceNumber: 'INV',
          customerId: 'c1',
          customerName: 'Sharma Traders',
          grandTotal: 9000,
          invoiceDate: _day,
          dueDate: _day,
          createdAt: _day,
          updatedAt: _day,
        );

  @override
  Future<String> addExpense(ExpenseModel e) async {
    expenses.add(e);
    return 'e${expenses.length}';
  }

  @override
  Future<void> deleteExpense(String id) async => deletedExpenses.add(id);

  @override
  Future<String> addCustomer(CustomerModel c) async {
    if (c.phone.isEmpty) throw ArgumentError('Customer phone is required.');
    customers.add(c);
    return 'c9';
  }

  @override
  Future<List<CustomerModel>> getCustomersOnce() async => [
    CustomerModel(
      id: 'c1',
      name: 'Sharma Traders',
      phone: '9876543210',
      creditLimit: 5000,
      createdAt: _day,
      updatedAt: _day,
    ),
  ];

  @override
  Future<void> updateCustomerCredit(
    String id, {
    double? creditLimit,
    bool? creditHold,
    int? paymentTermDays,
    int? payDay,
  }) async => credit.add((id, creditLimit, creditHold));

  @override
  Future<ProductModel?> getProduct(String id) async => products[id];

  @override
  Future<List<VendorModel>> getVendorsOnce() async => [
    VendorModel(
      id: 'v1',
      name: 'Metro Wholesale',
      createdAt: _day,
      updatedAt: _day,
    ),
  ];

  @override
  Future<List<CategoryModel>> getCategoriesOnce() async => [
    CategoryModel(
      id: 'c2',
      name: 'Grocery',
      createdAt: _day,
      updatedAt: _day,
      createdBy: '',
      createdByName: '',
      updatedBy: '',
      updatedByName: '',
    ),
  ];

  @override
  Future<void> recordDamage({
    required String productId,
    required String productName,
    required int quantity,
    required String location,
    required String userId,
    required String userName,
    required String reason,
    String? expectedBaseUnit,
    DateTime? documentDate,
  }) async => damage.add({
    'id': productId,
    'quantity': quantity,
    'location': location,
    'reason': reason,
    'by': userName,
  });

  @override
  Future<void> addAuditLog(AuditLogModel log) async => audit.add(log);

  @override
  dynamic noSuchMethod(Invocation i) =>
      throw StateError('Unexpected call: ${i.memberName}');
}

Map<String, dynamic> _action(String tool, Map<String, dynamic> args) => {
  'tool': tool,
  'runs': 'app',
  'title': 'Title of $tool',
  'confirm_label': 'Do it',
  'fields': [
    {'label': 'Paid by', 'value': 'UPI'},
  ],
  'args': args,
};

void main() {
  late _Db db;
  late FakeFirebaseFirestore shop;
  late ChangeBook changes;
  late NovaActionRunner runner;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = _Db();
    shop = FakeFirebaseFirestore();
    changes = ChangeBook(companyId: 'c', firestore: shop);
    for (final p in db.products.values) {
      await shop.doc('companies/c/products/${p.id}').set(p.toMap());
    }
    runner = NovaActionRunner(
      db,
      userId: 'u1',
      userName: 'Asha',
      symbol: '₹',
      changes: changes,
    );
  });

  Future<Map<String, dynamic>> stored(String id) async =>
      (await shop.doc('companies/c/products/$id').get()).data()!;

  test('the app can do everything the assistant can propose', () {
    final listed =
        (jsonDecode(File('rag_backend/actions.json').readAsStringSync())
                as List)
            .cast<Map<String, dynamic>>();
    expect({
      for (final a in listed) a['name']: a['permission'],
    }, NovaActionRunner.permissions);
    expect({
      for (final a in listed)
        if (a['feature'] != '') a['name']: a['feature'],
    }, NovaActionRunner.features);
    final known = AppPermissions.all.map((p) => p.key).toSet();
    for (final a in listed) {
      final name = a['name'] as String;
      expect(known, contains(a['permission']), reason: name);
      expect(
        runner.canRun(name) || NovaActionRunner.opensSomething.contains(name),
        isTrue,
        reason: '$name has no executor',
      );
      final feature = a['feature'] as String;
      if (feature.isNotEmpty) {
        expect(FeatureMap.getById(feature), isNotNull, reason: feature);
      }
    }
  });

  group('payments', () {
    late _Khata khata;

    setUp(() {
      khata = _Khata();
      runner = NovaActionRunner(
        db,
        userId: 'u1',
        userName: 'Asha',
        khata: khata,
      );
    });

    Map<String, dynamic> payment() => _action('record_payment', {
      'customer': 'Sharma Traders',
      'method': 'upi',
      'owed_after': 3000,
      'allocations': [
        {'invoice_id': 'i7', 'invoice_number': 'INV-7', 'amount': 8000},
        {'invoice_id': 'i9', 'invoice_number': 'INV-9', 'amount': 2000},
      ],
    });

    test('are one slip for the person, on the bills the card named', () async {
      final outcome = await runner.run(payment());
      expect(outcome.ok, isTrue);
      final ask = khata.asked.single;
      expect(ask.party.id, 'c1');
      expect((ask.ways.single.method, ask.ways.single.amount), ('upi', 10000));
      expect(ask.openBillIds, ['i7', 'i9']);
      expect(ask.first, 'i7');
      expect(outcome.message, contains('₹10,000.00'));
      // As the khata says it, not as Nova reckoned.
      expect(outcome.message, contains('still owe **₹3,900.00**'));
      expect(db.audit.single.action, 'nova_record_payment');
      expect(db.audit.single.userName, 'Asha');

      final back = await outcome.undo!();
      expect(back.ok, isTrue);
      expect(khata.takenBack, [ask.receiptId]);
    });

    test('record nothing when the shop refuses it', () async {
      khata.refuses = const KhataException('There is nothing left to pay.');
      final outcome = await runner.run(payment());
      expect(outcome.changedNothing, isTrue);
      expect(
        outcome.message,
        'Nothing was recorded: There is nothing left to pay.',
      );
      expect(db.audit, isEmpty);
    });

    test('record nothing when the bill is gone', () async {
      db.goneBills = {'i7'};
      final outcome = await runner.run(payment());
      expect(outcome.changedNothing, isTrue);
      expect(khata.asked, isEmpty);
    });
  });

  group('prices', () {
    Map<String, dynamic> change() => _action('change_price', {
      'field': 'sellingPrice',
      'changes': [
        {'product_id': 'p1', 'name': 'Parle-G', 'from': 85, 'to': 90},
        {'product_id': 'p2', 'name': 'Lays', 'from': 20, 'to': 21},
      ],
    });

    test('are written, logged and can be put back', () async {
      final outcome = await runner.run(change());
      final p1 = await stored('p1');
      expect((p1['sellingPrice'], p1['costPrice']), (90.0, 10.0));
      expect(p1['updatedByName'], 'Asha');
      final history = await shop.collection('companies/c/priceHistory').get();
      expect(
        {
          for (final h in history.docs)
            h['productId']: (h['oldValue'], h['newValue']),
        },
        {'p1': (85.0, 90.0), 'p2': (20.0, 21.0)},
      );
      final back = await outcome.undo!();
      expect((await stored('p1'))['sellingPrice'], 85.0);
      expect((await stored('p2'))['sellingPrice'], 20.0);
      expect(back.message, contains('Put all 2 prices back'));
    });

    test('stand on the page What was changed, for any other day', () async {
      await runner.run(change());
      final line = (await changes.latest()).single;
      expect(
        (line.title, line.count, line.byName, line.kind),
        ('New prices, by Nova', 2, 'Asha', ChangeKind.prices),
      );
      await changes.putBack(line.id, userId: 'u1', userName: 'Asha');
      expect((await stored('p1'))['sellingPrice'], 85.0);
    });

    test('someone else changed meanwhile are left alone', () async {
      await shop.doc('companies/c/products/p1').update({'sellingPrice': 88});
      final outcome = await runner.run(change());
      expect((await stored('p1'))['sellingPrice'], 88);
      expect((await stored('p2'))['sellingPrice'], 21.0);
      expect(outcome.message, contains('left 1 alone'));
    });

    test('that got another price since stay when it is undone', () async {
      final outcome = await runner.run(change());
      await shop.doc('companies/c/products/p1').update({'sellingPrice': 95});
      final back = await outcome.undo!();
      expect((await stored('p1'))['sellingPrice'], 95);
      expect((await stored('p2'))['sellingPrice'], 20.0);
      expect(
        back.message,
        'Put 1 back. 1 got another price since, so I left it.',
      );
    });
  });

  test('an expense can be undone', () async {
    final outcome = await runner.run(
      _action('add_expense', {
        'amount': 500,
        'category': 'other',
        'label': 'Tea',
        'method': 'cash',
        'paid': true,
      }),
    );
    final saved = db.expenses.single;
    expect(
      (saved.amount, saved.categoryLabel, saved.isPaid),
      (500, 'Tea', true),
    );
    await outcome.undo!();
    expect(db.deletedExpenses, ['e1']);
  });

  test('credit writes only what was asked, and restores it', () async {
    final outcome = await runner.run(
      _action('set_credit', {
        'customer': 'Sharma Traders',
        'customer_id': 'c1',
        'credit_limit': 20000,
      }),
    );
    expect(db.credit.single, ('c1', 20000.0, null));
    await outcome.undo!();
    expect(db.credit.last, ('c1', 5000.0, null));
  });

  test('supplier, category and damage reach the right records', () async {
    final products = [
      {'product_id': 'p1', 'name': 'Parle-G'},
    ];
    await runner.run(
      _action('set_supplier', {
        'supplier': 'metro wholesale',
        'products': products,
      }),
    );
    expect((await stored('p1'))['preferredVendorId'], 'v1');
    final moved = await runner.run(
      _action('set_category', {'category': 'Grocery', 'products': products}),
    );
    expect((await stored('p1'))['categoryId'], 'c2');
    await moved.undo!();
    expect((await stored('p1'))['categoryName'], 'Snacks');
    await runner.run(
      _action('report_damage', {
        'product_id': 'p1',
        'product': 'Parle-G',
        'quantity': 2,
        'location': 'Front',
        'reason': 'Expired',
      }),
    );
    expect(db.damage.single['quantity'], 2);
    expect(db.damage.single['location'], 'Front');
  });

  test("the app's own refusal is what the person reads", () async {
    final outcome = await runner.run(
      _action('add_customer', {'name': 'Ravi', 'phone': ''}),
    );
    expect(outcome.ok, isFalse);
    expect(outcome.message, contains('phone is required'));
    expect((await runner.run(_action('fly', {}))).ok, isFalse);
  });

  group('opening screens', () {
    test('by name, by other names, and in Hinglish', () {
      String? only(String said) {
        final found = NovaOpen.match(said);
        return found?.length == 1 ? found!.single.id : found?.toString();
      }

      expect(only('open expenses'), 'expenses');
      expect(only('open day book'), 'dayBook');
      expect(only('Open the GST report'), 'taxSummary');
      expect(only('gst report kholo'), 'taxSummary');
      expect(only('go to my purchase orders'), 'purchaseOrders');
      expect(only('take me to settings'), 'settings');
      expect(only('open suppliers'), 'vendors');
      expect(only('open new bill'), 'createInvoice');
      expect(only('open profit & loss'), 'profitLoss');
    });

    test('every screen answers to its own name', () {
      for (final screen in NovaOpen.screens) {
        final found = NovaOpen.match('open ${screen.label}');
        expect(found?.map((s) => s.id), contains(screen.id));
      }
    });

    test('questions and other requests are not screens', () {
      for (final said in [
        'show low stock',
        'what is my stock value',
        'order 5 milk',
        'is the shop open',
        'low stock',
      ]) {
        expect(NovaOpen.match(said), isNull, reason: said);
      }
      expect(NovaOpen.match('open the pod bay doors'), isEmpty);
    });

    test('say why when they cannot be opened', () {
      final expenses = NovaOpen.byId('expenses')!;
      const nobody = FeatureVisibility(permissions: {});
      expect(NovaOpen.blocked(expenses, nobody), contains("may not open"));
      final off = FeatureVisibility(
        permissions: const {'canViewExpenses': true},
        gates: FeatureGateState(hiddenFeatures: {expenses.id}),
      );
      expect(NovaOpen.blocked(expenses, off), isNotNull);
      expect(
        NovaOpen.blocked(
          expenses,
          const FeatureVisibility(permissions: {'canViewExpenses': true}),
        ),
        isNull,
      );
    });
  });

  group('in the chat', () {
    late List<Map<String, dynamic>> carried;
    late List<String> opened;
    late NovaOutcome result;
    late List<String> asked;

    setUp(() {
      carried = [];
      opened = [];
      asked = [];
      result = const NovaOutcome('Recorded **₹5,000.00**.');
    });

    Widget screen(RagResponse Function(String q) reply) => MaterialApp(
      theme: AppTheme.lightTheme,
      home: AiChatScreen(
        contextBuilder: (_) async => '',
        carryOut: (_, action) async {
          carried.add(action);
          return result;
        },
        openScreen: (_, s) {
          opened.add(s.id);
          return 'Opened **${s.label}**.';
        },
        askStream:
            (
              q, {
              String context = '',
              List<Map<String, String>> history = const [],
            }) async* {
              asked.add(q);
              yield {'type': 'done', 'response': reply(q)};
            },
      ),
    );

    Future<void> say(WidgetTester tester, String text) async {
      await tester.enterText(find.byType(TextField), text);
      await tester.pump();
      await tester.tap(find.byTooltip('Send'));
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 60));
      }
    }

    RagResponse card(String _) => RagResponse(
      '**Title of record_payment**\n- Paid by: UPI',
      responseKind: 'preview',
      pendingAction: _action('record_payment', {'amount': 5000}),
    );

    testWidgets('one card, no duplicate text, carried out here once', (
      tester,
    ) async {
      await tester.pumpWidget(screen(card));
      await tester.pump(const Duration(milliseconds: 600));
      await say(tester, 'Sharma paid 5000');
      expect(find.byType(ChatActionCard), findsOneWidget);
      expect(find.text('Title of record_payment'), findsOneWidget);
      expect(find.textContaining('Paid by: UPI'), findsNothing);

      await tester.tap(find.text('Do it'));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 60));
      }
      expect(carried, hasLength(1));
      expect(asked, ['Sharma paid 5000'], reason: 'confirm stays in the app');
      expect(find.text('Do it'), findsNothing);
      expect(find.textContaining('Recorded'), findsOneWidget);
      await tester.pump(const Duration(seconds: 3));
    });

    testWidgets('typing yes or no settles the card', (tester) async {
      await tester.pumpWidget(screen(card));
      await tester.pump(const Duration(milliseconds: 600));
      await say(tester, 'Sharma paid 5000');
      await say(tester, 'no');
      expect(carried, isEmpty);
      expect(find.textContaining('nothing changed'), findsOneWidget);
      await say(tester, 'Sharma paid 5000');
      await say(tester, 'yes');
      expect(carried, hasLength(1));
      await tester.pump(const Duration(seconds: 3));
    });

    testWidgets('a refusal leaves the card up to try again', (tester) async {
      result = const NovaOutcome.failed('Nothing was recorded: no connection.');
      await tester.pumpWidget(screen(card));
      await tester.pump(const Duration(milliseconds: 600));
      await say(tester, 'Sharma paid 5000');
      await tester.tap(find.text('Do it'));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Do it'), findsOneWidget);
      expect(find.textContaining('no connection'), findsOneWidget);
      await tester.pump(const Duration(seconds: 3));
    });

    testWidgets('the other thing said in the same breath comes next', (
      tester,
    ) async {
      result = NovaOutcome(
        'Recorded **₹5,000** from **Sharma**.',
        next: RagResponse(
          '**₹2,000** received from **Gupta**. Shall I note it?',
          responseKind: 'preview',
          pendingAction: {
            ..._action('record_payment', {'amount': 2000}),
            'title': 'Record 2,000 from Gupta',
          },
        ),
      );
      await tester.pumpWidget(screen(card));
      await tester.pump(const Duration(milliseconds: 600));
      await say(tester, 'Sharma paid 5000 and Gupta 2000');
      await tester.tap(find.text('Do it'));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 60));
      }
      expect(find.textContaining('Recorded'), findsOneWidget);
      expect(find.text('Record 2,000 from Gupta'), findsOneWidget);
      expect(find.text('Do it'), findsOneWidget, reason: 'only the new card');
      expect(carried, hasLength(1), reason: 'and that one waits for a yes');
      await tester.pump(const Duration(seconds: 3));
    });

    testWidgets('opening a screen never reaches the server', (tester) async {
      await tester.pumpWidget(screen(card));
      await tester.pump(const Duration(milliseconds: 600));
      await say(tester, 'open expenses');
      expect(opened, ['expenses']);
      expect(asked, isEmpty);
      expect(find.textContaining('Opened'), findsOneWidget);
      await tester.pump(const Duration(seconds: 3));
    });

    testWidgets('a next step is said to Nova like anything else', (
      tester,
    ) async {
      await tester.pumpWidget(
        screen(
          (q) => q.startsWith('remind')
              ? card(q)
              : const RagResponse(
                  'Sharma owes the most.',
                  actions: [
                    {
                      'label': 'Remind Sharma',
                      'icon': 'remind',
                      'prompt': 'remind Sharma to pay',
                    },
                  ],
                ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 600));
      await say(tester, 'who owes me');
      await tester.tap(find.text('Remind Sharma'));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 60));
      }
      expect(asked.last, 'remind Sharma to pay');
      expect(find.byType(ChatActionCard), findsOneWidget);
      await tester.pump(const Duration(seconds: 3));
    });
  });

  testWidgets('the card fits a small phone at double text size', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final action = {
      ..._action('change_price', {}),
      'title': 'Change 7 selling prices',
      'warning': '2 of these would then sell at or below cost.',
      'targets': [
        for (var i = 0; i < 7; i++)
          {
            'name': 'Extra Long Product Name For Layout $i',
            'before': '₹1,150.00',
            'after': '₹1,207.50',
          },
      ],
    };
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: const TextScaler.linear(2)),
          child: child!,
        ),
        home: Scaffold(
          body: SingleChildScrollView(
            child: ChatActionCard(action: action, onDecision: (_) {}),
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(find.text('Show 2 more'), findsOneWidget);
    await tester.ensureVisible(find.text('Show 2 more'));
    await tester.tap(find.text('Show 2 more'));
    await tester.pump();
    expect(find.textContaining('Layout 6'), findsOneWidget);
    expect(
      ChatMessage.fromJson({'text': '', 'actions': <dynamic>[]}).actions,
      isEmpty,
    );
  });
}
