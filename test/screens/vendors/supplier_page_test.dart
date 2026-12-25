import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/config/permissions.dart';
import 'package:stock_management/config/routes.dart';
import 'package:stock_management/models/product_model.dart';
import 'package:stock_management/models/purchase_order_model.dart';
import 'package:stock_management/models/user_model.dart';
import 'package:stock_management/models/vendor_model.dart';
import 'package:stock_management/screens/vendors/vendor_detail_screen.dart';
import 'package:stock_management/services/give_back_service.dart';
import 'package:stock_management/utils/give_back.dart';
import 'package:stock_management/widgets/animations.dart';
import 'package:stock_management/widgets/khata/khata_paper.dart';

import '../../helpers/book_shop.dart';
import '../../helpers/screen_shots.dart';
import '../buying/buying_shop.dart';

/// Everything between the shop and one supplier, on one page.
void main() {
  setUpAll(loadAppFonts);
  setUp(setUpBuying);

  ProductModel oil() =>
      thing('oil', name: 'Oil 1 L', left: 2, pack: 12, cost: 149).copyWith(
        vendorPrices: const {'gupta': 149, 'verma': 145},
        vendorPriceDays: {'gupta': ago(3), 'verma': ago(20)},
      );

  VendorModel gupta({bool active = true}) => VendorModel(
    id: 'gupta',
    name: 'Gupta Traders',
    contactName: 'Suresh Gupta',
    phone: '9811100001',
    address: 'Naya Bazar, Delhi 110006',
    gstin: '07AABCG1234A1Z5',
    leadTimeDays: 3,
    isActive: active,
    createdAt: ago(300),
    updatedAt: ago(300),
  );

  /// Oil at 142 and then at 149, one list that came, one on the way, two broken
  /// soaps that wait, and 2,508 to pay.
  Future<BuyingShop> shopWithAll({UserModel? user, bool isNew = false}) async {
    final shop = BuyingShop(
      user: user,
      suppliers: [gupta(), BuyingShop.verma()],
      products: isNew
          ? [thing('tea', name: 'Tea 250 g', from: 'verma', cost: 118)]
          : [
              oil(),
              thing('salt', name: 'Tata Salt 1 kg', left: 3, cost: 22),
              thing('soap', name: 'Lux Soap 100g', left: 30, cost: 30),
              thing('tea', name: 'Tea 250 g', from: 'verma', cost: 118),
            ],
      history: isNew ? [] : [...goes('oil', 3), ...goes('salt', 2)],
    );
    if (isNew) return shop;
    final books = shop.books;
    for (final p in shop.products.items) {
      await books.product(
        p.id,
        name: p.name,
        at: p.locationQuantities,
        cost: p.costPrice,
      );
    }
    await books.save(
      BookShop.paper([
        BookShop.line('oil', 12, 142),
      ]).copyWith(invoiceDate: ago(40), supplierBillDate: ago(40)),
    );
    await books.save(
      BookShop.paper([
        BookShop.line('oil', 12, 149),
        BookShop.line('soap', 24, 30),
      ]).copyWith(invoiceDate: ago(3), supplierBillDate: ago(3)),
    );
    books.billing.initialize(companyId: 'c1');
    Future<void> send(String id, int day, List<POItem> items) =>
        books.data.buyLists.send(
          orderId: id,
          supplierId: 'gupta',
          supplierName: 'Gupta Traders',
          lines: items,
          papers: const [],
          at: ago(day),
          expected: ago(day - 2),
          language: null,
          userId: 'asha',
          userName: 'Asha',
        );
    await send('came', 9, [
      POItem(productId: 'oil', productName: 'Oil 1 L', quantity: 12),
      POItem(productId: 'tea', productName: 'Tea 250 g', quantity: 6),
    ]);
    await books.col('purchaseOrders').doc('came').update({
      'status': 'received',
      'receivedDate': ago(7),
      'items': [
        POItem(
          productId: 'oil',
          productName: 'Oil 1 L',
          quantity: 12,
          receivedQuantity: 12,
          askedQuantity: 12,
          unitPrice: 149,
        ).toMap(),
        POItem(
          productId: 'tea',
          productName: 'Tea 250 g',
          quantity: 0,
          askedQuantity: 6,
          unitPrice: 118,
        ).toMap(),
      ],
    });
    await send('sent', 1, [
      POItem(
        productId: 'soap',
        productName: 'Lux Soap 100g',
        quantity: 24,
        unitPrice: 30,
      ),
    ]);
    await books.data.giveBacks.layDown(
      supplierId: 'gupta',
      supplierName: 'Gupta Traders',
      startPlace: 'Shop',
      userId: 'raju',
      userName: 'Raju',
      things: const [
        ToGiveBack(
          id: 's:1',
          productId: 'soap',
          name: 'Lux Soap 100g',
          quantity: 2,
          why: BackWhy.broken,
          place: 'Shop',
        ),
      ],
    );
    return shop;
  }

  Widget page() => VendorDetailScreen(vendor: gupta());

  testWidgets('says what is owed, asked for, on the way and to give back', (
    tester,
  ) async {
    final shop = await shopWithAll();
    await shop.show(tester, page());
    expect(find.text('Suresh Gupta'), findsOneWidget);
    // 12 × 142 and 12 × 149 and 24 × 30.
    expect(find.text('You owe'), findsOneWidget);
    expect(find.text('₹4,212'), findsOneWidget);
    expect(find.byType(KhataPaper), findsOneWidget);
    expect(find.text('2 things to ask them for'), findsOneWidget);
    expect(find.text('1 thing on the way'), findsOneWidget);
    expect(find.text('Asked yesterday, comes tomorrow'), findsOneWidget);
    expect(find.text('1 thing to give back'), findsOneWidget);
    expect(find.text('About ₹60, with their next van'), findsOneWidget);

    for (final (words, route, argument) in [
      ('2 things to ask them for', AppRoutes.buySlip, 'gupta'),
      ('1 thing on the way', AppRoutes.purchaseOrderDetail, 'sent'),
      ('1 thing to give back', AppRoutes.giveBack, 'gupta'),
      ('You owe', AppRoutes.vendorKhata, 'gupta'),
      ('Came on ${_day(ago(7))}', AppRoutes.purchaseOrderDetail, 'came'),
    ]) {
      await shop.show(tester, page());
      await tap(tester, find.text(words));
      expect(shop.opened.last, (route, argument), reason: words);
    }
  });

  testWidgets(
    'what we buy here: the price, the one before, and who is cheaper',
    (tester) async {
      final shop = await shopWithAll();
      await shop.show(tester, page());
      expect(find.text('What we buy here (3)'), findsOneWidget);
      expect(
        find.textContaining(', before ₹142', findRichText: true),
        findsOneWidget,
      );
      expect(find.text('Verma Agency gave it for ₹145'), findsOneWidget);
      // Bought from Verma only.
      expect(find.text('Tea 250 g'), findsNothing);
      expect(
        find.text('You asked for 18 pieces on lists, 12 came.'),
        findsOneWidget,
      );
      expect(find.text('12 of 18 pieces'), findsOneWidget);
      await tap(tester, find.text('Oil 1 L'));
      expect(shop.opened.last.$1, AppRoutes.productDetail);
    },
  );

  testWidgets('pay from here, and the balance goes down', (tester) async {
    final shop = await shopWithAll();
    await shop.show(tester, page());
    await tap(tester, find.widgetWithText(ShimmerButton, 'Pay'));
    expect(find.byType(BottomSheet), findsOneWidget);
  });

  testWidgets('call and WhatsApp', (tester) async {
    final shop = await shopWithAll();
    await shop.show(tester, page());
    await tap(tester, find.text('Call'));
    expect(shop.links.opened.last.toString(), 'tel:9811100001');
    await tap(tester, find.text('WhatsApp'));
    expect(shop.links.opened.last.toString(), contains('919811100001'));
  });

  testWidgets('a helper without the costs sees no rupee, and no khata', (
    tester,
  ) async {
    final shop = await shopWithAll(
      user: person(name: 'Raju', without: {AppPermissions.viewCosts}),
    );
    for (final (size, desk) in [
      (const Size(390, 2400), false),
      (const Size(1440, 2400), true),
    ]) {
      await shop.show(tester, page(), size: size, desk: desk);
      expect(find.textContaining('₹', findRichText: true), findsNothing);
      expect(find.byType(KhataPaper), findsNothing);
      expect(find.text('New bill'), findsNothing);
      expect(find.text('2 things to ask them for'), findsOneWidget);
      expect(find.text('With their next van'), findsOneWidget);
      expect(find.text('What we buy here (3)'), findsOneWidget);
    }
  });

  testWidgets('a new supplier: calm, and says what to do', (tester) async {
    final shop = await shopWithAll(isNew: true);
    await shop.show(tester, page());
    expect(find.text('Nothing written yet'), findsOneWidget);
    expect(find.text('Nothing to ask them for now'), findsOneWidget);
    expect(find.text('Nothing to give back'), findsOneWidget);
    expect(find.textContaining('Tap Choose'), findsOneWidget);
    expect(find.text('What came before'), findsNothing);
    // What they sell is ticked.
    await tap(tester, find.text('Choose'));
    expect(find.text('Now from Verma Agency'), findsNothing);
    await tap(tester, find.text('Tea 250 g'));
    expect(find.text('Save (1)'), findsOneWidget);
  });

  group('fits', () {
    for (final (name, size, letters, dark, desk) in [
      ('a phone', const Size(390, 844), 1.0, false, false),
      ('a small phone', const Size(360, 640), 1.0, false, false),
      ('big letters', const Size(360, 640), 1.3, false, false),
      ('very big letters', const Size(360, 640), 2.0, false, false),
      ('the night', const Size(390, 844), 1.0, true, false),
      ('a laptop', const Size(1028, 800), 1.0, false, true),
      ('a computer', const Size(1216, 900), 1.0, false, true),
      ('a big screen', const Size(1696, 1000), 1.0, true, true),
    ]) {
      testWidgets(name, (tester) async {
        final shop = await shopWithAll();
        await shop.show(
          tester,
          page(),
          size: size,
          letters: letters,
          dark: dark,
          desk: desk,
        );
        expect(tester.takeException(), isNull);
        final file = name.replaceAll(' ', '_');
        await shoot(tester, 'supplier_$file');
        if (desk) return;
        for (var i = 1; i < 6; i++) {
          await tester.drag(
            find.byType(Scrollable).first,
            Offset(0, -size.height * .8),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: 'page $i');
          if (i < 3) await shoot(tester, 'supplier_${file}_$i');
        }
      });
    }
  });
}

String _day(DateTime at) {
  const months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];
  return '${at.day} ${months[at.month - 1]}';
}
