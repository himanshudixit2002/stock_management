import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:stock_management/config/permissions.dart';
import 'package:stock_management/config/routes.dart';
import 'package:stock_management/config/theme.dart';
import 'package:stock_management/models/billing_settings_model.dart';
import 'package:stock_management/models/goods_in.dart';
import 'package:stock_management/models/invoice_model.dart';
import 'package:stock_management/models/product_model.dart';
import 'package:stock_management/models/user_model.dart';
import 'package:stock_management/models/vendor_model.dart';
import 'package:stock_management/providers/auth_provider.dart';
import 'package:stock_management/providers/billing_provider.dart';
import 'package:stock_management/providers/billing_settings_provider.dart';
import 'package:stock_management/providers/customer_provider.dart';
import 'package:stock_management/providers/goods_in_provider.dart';
import 'package:stock_management/providers/price_list_provider.dart';
import 'package:stock_management/providers/product_provider.dart';
import 'package:stock_management/providers/purchase_order_provider.dart';
import 'package:stock_management/providers/sales_order_provider.dart';
import 'package:stock_management/providers/settings_provider.dart';
import 'package:stock_management/providers/vendor_provider.dart';
import 'package:stock_management/screens/billing/create_invoice_screen.dart';
import 'package:stock_management/screens/billing/invoice_detail_screen.dart';
import 'package:stock_management/screens/orders/widgets/order_kit.dart';
import 'package:stock_management/services/goods_in_service.dart';
import 'package:stock_management/utils/date_formats.dart';

import '../../helpers/book_shop.dart';
import '../../helpers/firebase_test_setup.dart';

class _Auth extends AuthProvider {
  _Auth(this.user);
  final UserModel user;
  @override
  UserModel? get currentUser => user;
}

class _Settings extends SettingsProvider {
  _Settings(this.places);
  final List<String> places;
  @override
  String get companyId => 'c1';
  @override
  bool get vendorsEnabled => true;
  @override
  List<String> get locations => places;
}

class _BillSettings extends BillingSettingsProvider {
  _BillSettings(this._bill);
  final BillingSettings _bill;
  @override
  BillingSettings get settings => _bill;
  @override
  bool get billingEnabled => true;
}

class _Vendors extends VendorProvider {
  static final gupta = VendorModel(
    id: 'gupta',
    name: 'Gupta Traders',
    // The shop is in 27, so this one is in another state.
    gstin: '29AAPFU0939F1ZV',
    state: '29',
    createdAt: DateTime(2026),
    updatedAt: DateTime(2026),
  );
  @override
  List<VendorModel> get vendors => [gupta];
  @override
  List<VendorModel> get activeVendors => vendors;
  @override
  VendorModel? getVendorById(String id) => id == 'gupta' ? gupta : null;
}

class _Products extends ProductProvider {
  _Products(this.items);
  final List<ProductModel> items;
  final refreshed = <String>{};
  @override
  List<ProductModel> get analyticsProducts => items;
  @override
  Future<void> refreshProductsByIds(Iterable<String> ids) async =>
      refreshed.addAll(ids);
}

/// The form for a supplier's bill, on a pretend database.
void main() {
  setUpAll(setupFirebaseForTests);

  late BookShop shop;
  late _Products products;

  setUp(() async {
    shop = BookShop();
    await shop.product('oil', name: 'Oil 1 L', at: {'Godown': 2}, cost: 142);
    products = _Products([
      ProductModel(
        id: 'oil',
        name: 'Oil 1 L',
        categoryId: '',
        quantity: 2,
        costPrice: 142,
        taxRate: 5,
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      ),
    ]);
  });

  Future<void> open(
    WidgetTester tester,
    Widget page, {
    BillingSettings settings = const BillingSettings(
      businessState: '27',
      taxInclusive: true,
      defaultTaxRate: 18,
    ),
    List<String> places = const ['Godown', 'Shop'],
    UserModel? user,
    Size size = const Size(390, 2600),
    void Function(RouteSettings)? onOpen,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    shop.orders.initialize(companyId: 'c1');
    shop.billing.initialize(companyId: 'c1');
    await tester.pumpWidget(
      MultiProvider(
        // A page that was closed does not stay closed for the next one.
        key: UniqueKey(),
        providers: [
          ChangeNotifierProvider<AuthProvider>(
            create: (_) => _Auth(user ?? testOwner()),
          ),
          ChangeNotifierProvider<BillingSettingsProvider>(
            create: (_) => _BillSettings(settings),
          ),
          ChangeNotifierProvider<BillingProvider>.value(value: shop.billing),
          ChangeNotifierProvider(create: (_) => CustomerProvider()),
          ChangeNotifierProvider<VendorProvider>(create: (_) => _Vendors()),
          ChangeNotifierProvider<SettingsProvider>(
            create: (_) => _Settings(places),
          ),
          ChangeNotifierProvider(create: (_) => PriceListProvider()),
          ChangeNotifierProvider(create: (_) => SalesOrderProvider()),
          ChangeNotifierProvider<PurchaseOrderProvider>.value(
            value: shop.orders,
          ),
          ChangeNotifierProvider<ProductProvider>.value(value: products),
          ChangeNotifierProvider(
            create: (_) => GoodsInProvider(
              serviceFor: (_) =>
                  GoodsInService(companyId: 'c1', firestore: shop.db),
            ),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: page,
          onGenerateRoute: (settings) {
            onOpen?.call(settings);
            return MaterialPageRoute<void>(
              settings: settings,
              builder: (_) => const Scaffold(body: Text('another page')),
            );
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<InvoiceModel> saveIt(WidgetTester tester) async {
    await tester.tap(find.text('Save the bill'));
    await tester.pumpAndSettle();
    final bills = await tester.runAsync(
      () async => (await shop.col('invoices').get()).docs,
    );
    return InvoiceModel.fromMap(bills!.last.data(), bills.last.id);
  }

  Finder field(String label) => find.widgetWithText(TextFormField, label);

  testWidgets('knows the supplier, the GST and the place of an order', (
    tester,
  ) async {
    final order = await shop.ask({'oil': 10});
    await open(tester, CreateInvoiceScreen(purchaseOrderId: order));

    // The product has 5% of its own; 18% is only the usual rate.
    expect(
      tester.widget<TextFormField>(field('Tax %')).controller!.text,
      '5.0',
    );
    // Another state: one IGST, not CGST and SGST.
    expect(find.text('IGST'), findsOneWidget);
    // What the shop writes on its own shelf says nothing about this paper.
    expect(find.text('₹1,050.00'), findsWidgets);

    await tester.tap(find.byType(OrderPlaceField));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Shop').last);
    await tester.pumpAndSettle();
    await tester.enterText(field('Number on their bill (optional)'), 'GT/881');
    final bill = await saveIt(tester);

    expect(bill.grandTotal, 1050);
    expect(bill.igstTotal, 50);
    expect(bill.cgstTotal, 0);
    expect(bill.vendorGstin, '29AAPFU0939F1ZV');
    expect(bill.isInterState, isTrue);
    expect(bill.taxInclusive, isFalse);
    expect(bill.supplierBillNumber, 'GT/881');
    expect(await shop.shelf('oil'), {'Godown': 2, 'Shop': 10});
    expect(products.refreshed, {'oil'});
  });

  testWidgets('prices on the paper can have GST in them', (tester) async {
    await open(
      tester,
      const CreateInvoiceScreen(
        start: NewBillStart(kind: InvoiceType.purchase),
        vendorId: 'gupta',
        vendorName: 'Gupta Traders',
      ),
      settings: const BillingSettings(
        businessState: '27',
        costIncludesTax: true,
      ),
      places: const ['Shop'],
    );
    // Settings know it for buying prices, and it can be changed for one paper.
    final box = find.widgetWithText(
      CheckboxListTile,
      'The prices on their bill have GST in them',
    );
    expect(tester.widget<CheckboxListTile>(box).value, isTrue);
    await tester.tap(box);
    await tester.pumpAndSettle();
    expect(tester.widget<CheckboxListTile>(box).value, isFalse);
    // Nobody is asked where the goods go in a shop with one place.
    expect(find.text('Goods go to'), findsNothing);
  });

  testWidgets('writes what came and adds nothing a second time', (
    tester,
  ) async {
    final order = await shop.ask({'oil': 10});
    await shop.receive(order, {0: 8}, place: 'Godown');
    await open(tester, CreateInvoiceScreen(purchaseOrderId: order));
    expect(
      tester.widget<TextFormField>(field('How many (pcs)')).controller!.text,
      '8',
    );
    expect(find.text('Goods go to'), findsNothing);
    expect(find.textContaining('in your stock already'), findsOneWidget);

    final bill = await saveIt(tester);
    expect(bill.items.single.quantity, 8);
    expect(bill.items.single.location, 'Godown');
    expect(bill.stockDeducted, isFalse);
    expect(await shop.shelf('oil'), {'Godown': 10});
  });

  group('goods that came before their bill', () {
    final came = DateTime.now().subtract(const Duration(days: 1));
    final day = AppDates.shortDay.format(came);
    final ask = 'Their goods came on $day, 1 thing. Is this the bill for them?';

    GoodsInService goods() =>
        GoodsInService(companyId: 'c1', firestore: shop.db);
    GoodsIn oil({GoodsBill? bill, String vendor = 'gupta'}) => GoodsIn(
      id: 'goods_1',
      place: 'Shop',
      at: came,
      vendorId: vendor,
      vendorName: 'Gupta Traders',
      byId: 'raju',
      byName: 'Raju',
      lines: const [GoodsLine(productId: 'oil', name: 'Oil 1 L', paid: 12)],
      bill: bill,
    );
    Future<void> takeIn(GoodsIn what) =>
        goods().post(what, userId: 'raju', userName: 'Raju', mayMakeBill: true);
    Future<void> theirBill(
      WidgetTester tester, {
      void Function(RouteSettings)? onOpen,
    }) => open(
      tester,
      const CreateInvoiceScreen(
        start: NewBillStart(kind: InvoiceType.purchase),
        vendorId: 'gupta',
        vendorName: 'Gupta Traders',
      ),
      onOpen: onOpen,
    );
    Future<void> type(WidgetTester tester) async {
      await tester.ensureVisible(find.text('Choose a product'));
      await tester.tap(find.text('Choose a product'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Oil 1 L').last);
      await tester.pumpAndSettle();
      await tester.enterText(field('How many (pcs)'), '12');
      await tester.enterText(field('Price'), '150');
      await tester.pumpAndSettle();
    }

    testWidgets('it asks, and their list opens to write the prices', (
      tester,
    ) async {
      await takeIn(oil());
      RouteSettings? opened;
      await theirBill(tester, onOpen: (page) => opened = page);
      expect(find.text(ask), findsOneWidget);
      await tester.tap(find.text('Yes, for these goods'));
      await tester.pumpAndSettle();
      expect(opened!.name, AppRoutes.goodsIn);
      expect((opened!.arguments! as GoodsInStart).deliveryId, 'goods_1');
    });

    testWidgets('typed here already, the bill does not bring them again', (
      tester,
    ) async {
      await takeIn(oil());
      await theirBill(tester);
      await type(tester);
      // Nobody has answered.
      await tester.tap(find.text('Save the bill'));
      await tester.pumpAndSettle();
      expect((await shop.col('invoices').get()).docs, isEmpty);
      expect(find.textContaining('or they count twice'), findsOneWidget);

      await tester.tap(find.text('Yes, for these goods'));
      await tester.pumpAndSettle();
      expect(find.textContaining('in your stock already'), findsOneWidget);
      expect(find.text('Goods go to'), findsNothing);
      final bill = await saveIt(tester);
      expect(await shop.shelf('oil'), {'Godown': 2, 'Shop': 12});
      expect((bill.deliveryId, bill.stockDeducted), ('goods_1', false));
      expect(bill.grandTotal, 1890);
      // It brings what they cost.
      expect((await shop.one('products', 'oil'))['costPrice'], 150);
      // Cancelled, it takes none of them out, and it can be asked about again.
      expect(shop.billing.billOfDelivery('goods_1')?.id, bill.id);
      expect(await shop.cancel(bill.id), isTrue);
      expect(await shop.shelf('oil'), {'Godown': 2, 'Shop': 12});
      await tester.pumpAndSettle();
      expect(shop.billing.billOfDelivery('goods_1'), isNull);
    });

    testWidgets('for other goods, they come in as always', (tester) async {
      await takeIn(oil());
      await theirBill(tester);
      await tester.tap(find.text('No, other goods'));
      await tester.pumpAndSettle();
      expect(find.text(ask), findsNothing);
      await type(tester);
      final bill = await saveIt(tester);
      expect((bill.deliveryId, bill.stockDeducted), ('', true));
      expect(await shop.shelf('oil'), {'Godown': 2, 'Shop': 24});
    });

    testWidgets('nobody is asked about goods with a bill, or of others', (
      tester,
    ) async {
      await takeIn(oil(bill: const GoodsBill(total: 1800)));
      await theirBill(tester);
      expect(find.textContaining('Their goods came'), findsNothing);
      expect((await shop.col('invoices').get()).docs, hasLength(1));

      shop = BookShop();
      await shop.product('oil', name: 'Oil 1 L', at: {'Godown': 2}, cost: 142);
      await takeIn(oil(vendor: 'sharma'));
      await theirBill(tester);
      expect(find.textContaining('Their goods came'), findsNothing);
    });
  });

  testWidgets('put down unfinished, it goes on with everything on it', (
    tester,
  ) async {
    await open(
      tester,
      const CreateInvoiceScreen(
        start: NewBillStart(kind: InvoiceType.purchase),
        vendorId: 'gupta',
        vendorName: 'Gupta Traders',
      ),
    );
    await tester.tap(find.text('Choose a product'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Oil 1 L'));
    await tester.pumpAndSettle();
    await tester.enterText(field('How many (pcs)'), '6');
    await tester.enterText(field('Price'), '140');
    await tester.enterText(field('Number on their bill (optional)'), 'GT/882');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Finish it later'));
    await tester.pumpAndSettle(const Duration(seconds: 1));
    final draft = (await tester.runAsync(() => shop.all('invoices')))!.single;
    expect((draft['status'], draft['invoiceNumber']), ('draft', ''));
    expect(await shop.shelf('oil'), {'Godown': 2});

    final id = (await shop.col('invoices').get()).docs.single.id;
    await open(tester, CreateInvoiceScreen(start: NewBillStart(draftId: id)));
    await tester.pumpAndSettle();
    expect(field('6'), findsOneWidget);
    expect(find.text('GT/882'), findsOneWidget);
    final bill = await saveIt(tester);
    expect(
      (bill.id, bill.isDraft, bill.invoiceNumber),
      (id, false, 'BILL-0001'),
    );
    expect((bill.grandTotal, bill.supplierBillNumber), (882, 'GT/882'));
    expect(await shop.shelf('oil'), {'Godown': 2, 'Shop': 6});
    expect(await shop.all('invoices'), hasLength(1));
  });

  testWidgets('says when the same paper was written down before', (
    tester,
  ) async {
    await shop.col('invoices').add({
      ...BookShop.paper([
        BookShop.line('oil', 1, 1),
      ], on: DateTime(2026, 12, 3)).toMap(),
      'supplierBillNumber': 'GT/881',
      'createdAt': Timestamp.fromDate(DateTime(2026, 12, 3)),
    });
    await open(
      tester,
      const CreateInvoiceScreen(
        start: NewBillStart(kind: InvoiceType.purchase),
        vendorId: 'gupta',
        vendorName: 'Gupta Traders',
      ),
    );
    await tester.enterText(field('Number on their bill (optional)'), 'gt/881 ');
    await tester.pumpAndSettle();
    expect(
      find.text('You wrote this bill down on 3 Dec 2026.'),
      findsOneWidget,
    );
  });

  group('the page of a bill', () {
    Future<String> bought({int sold = 0}) async {
      final id = await shop.save(
        BookShop.paper([BookShop.line('oil', 12, 149, place: 'Shop')]),
      );
      if (sold > 0) {
        await shop.save(
          BookShop.paper(
            [BookShop.line('oil', sold, 160, place: 'Shop')],
            customer: 'mehta',
            number: 'S-1',
          ),
        );
      }
      return id!;
    }

    Future<void> chooseCancel(WidgetTester tester) async {
      await tester.tap(find.byTooltip('What else can be done'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel this bill'));
      await tester.pumpAndSettle();
    }

    testWidgets('cancels it with its goods', (tester) async {
      final id = await bought();
      await open(tester, InvoiceDetailScreen(invoiceId: id));
      await chooseCancel(tester);
      expect(find.textContaining('leave your stock again'), findsOneWidget);
      await tester.tap(find.text('Yes, cancel it'));
      await tester.pumpAndSettle(const Duration(seconds: 2));
      expect((await shop.bill(id)).isCancelled, isTrue);
      expect(products.refreshed, {'oil'});
    });

    testWidgets('asks once more when some of the goods are sold', (
      tester,
    ) async {
      final id = await bought(sold: 5);
      await open(tester, InvoiceDetailScreen(invoiceId: id));
      await chooseCancel(tester);
      await tester.tap(find.text('Yes, cancel it'));
      await tester.pumpAndSettle();
      expect(find.text('Some of it is sold already'), findsOneWidget);
      await tester.tap(find.text('No'));
      await tester.pumpAndSettle();
      expect((await shop.bill(id)).isCancelled, isFalse);

      await chooseCancel(tester);
      await tester.tap(find.text('Yes, cancel it'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Yes, cancel it'));
      await tester.pumpAndSettle(const Duration(seconds: 2));
      expect((await shop.bill(id)).isCancelled, isTrue);
      expect(await shop.shelf('oil'), {'Godown': 2, 'Shop': 7});
    });

    testWidgets('sends somebody without a stock right to the owner', (
      tester,
    ) async {
      final id = await bought();
      await open(
        tester,
        InvoiceDetailScreen(invoiceId: id),
        user:
            UserModel(
                uid: 'u9',
                name: 'Kiran',
                email: 'k@shop.com',
                role: 'staff',
                companyId: 'c1',
                createdAt: DateTime(2026),
              )
              ..resolvedPermissions = {
                ...AppPermissions.allFalse(),
                AppPermissions.viewInvoices: true,
                AppPermissions.editInvoices: true,
                AppPermissions.viewCosts: true,
              },
      );
      await chooseCancel(tester);
      expect(find.text('Yes, cancel it'), findsNothing);
      expect(find.textContaining('Ask the owner'), findsOneWidget);
      expect((await shop.bill(id)).isCancelled, isFalse);
    });

    testWidgets('has no credit note for a supplier', (tester) async {
      final id = await bought();
      await shop.col('invoices').doc(id).update({'amountPaid': 100.0});
      await open(tester, InvoiceDetailScreen(invoiceId: id));
      expect(find.byKey(const Key('bill-do-goodsBack')), findsNothing);
      await tester.tap(find.byTooltip('What else can be done'));
      await tester.pumpAndSettle();
      expect(find.text('Goods came back'), findsNothing);
      expect(find.text('The price was wrong'), findsNothing);
    });
  });
}
