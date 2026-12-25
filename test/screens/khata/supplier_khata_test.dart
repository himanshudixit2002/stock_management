import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:stock_management/config/permissions.dart';
import 'package:stock_management/config/routes.dart';
import 'package:stock_management/models/invoice_model.dart';
import 'package:stock_management/models/vendor_model.dart';
import 'package:stock_management/providers/khata_provider.dart';
import 'package:stock_management/screens/vendors/supplier_khata_screen.dart';
import 'package:stock_management/screens/vendors/vendor_detail_screen.dart';
import 'package:stock_management/screens/vendors/vendor_list_screen.dart';
import 'package:stock_management/services/khata_service.dart';
import 'package:stock_management/utils/currency.dart';
import 'package:stock_management/utils/desk.dart';

import '../../helpers/exact_firestore.dart';
import '../../helpers/firebase_test_setup.dart';
import '../inside/people_test_app.dart' show PeopleShop;
import 'khata_shop.dart';

/// What the shop owes: the khata the other way round.
void main() {
  setUpAll(setupFirebaseForTests);

  final gupta = VendorModel(
    id: 'gupta',
    name: 'Gupta Traders',
    phone: '9822200001',
    createdAt: ago(300),
    updatedAt: ago(300),
  );
  const page = SupplierKhataScreen(vendorId: 'gupta');

  Future<KhataShop> shop({KhataShop? of}) async {
    final s = (of ?? KhataShop())..suppliers = [gupta];
    await s.has([
      sale(
        'P1',
        5000,
        customer: 'gupta',
        name: 'Gupta Traders',
        type: InvoiceType.purchase,
        daysAgo: 9,
      ),
    ]);
    return s;
  }

  String owed(WidgetTester tester) =>
      tester.widget<Text>(find.byKey(const Key('khata-owed'))).data!;
  Future<void> tap(WidgetTester tester, Finder what) async {
    await tester.ensureVisible(what);
    await tester.pumpAndSettle();
    await tester.tap(what);
    await tester.pumpAndSettle();
  }

  testWidgets('the old balance, money paid, and a slip taken back', (
    tester,
  ) async {
    final s = await shop();
    await s.show(tester, page);
    expect(find.text('You took'), findsOneWidget);
    expect(find.text('You paid'), findsOneWidget);
    expect(find.text('You have to pay'), findsOneWidget);
    expect(owed(tester), '₹5,000');

    await tap(tester, find.text('Old balance?'));
    await tester.enterText(find.byKey(const Key('old-amount')), '12000.50');
    await tester.pumpAndSettle();
    await tap(tester, find.text('Write it in the khata').last);
    expect(owed(tester), '₹17,000.50');

    // The oldest first, and that is the old book.
    await tap(tester, find.byKey(const Key('khata-take')));
    await tester.enterText(find.byKey(const Key('take-amount')), '13000.50');
    await tester.pumpAndSettle();
    await tap(tester, find.text('Bank'));
    expect(find.text('₹4,000 will be left.'), findsOneWidget);
    await tap(tester, find.text('Pay ₹13,000.50'));
    await tap(tester, find.byKey(const Key('slip-done')));
    expect(owed(tester), '₹4,000');
    final khata = await s.read('khata', 'gupta');
    expect(
      (khata['side'], khata['old'], khata['oldLeft']),
      ('supplier', 12000.5, 0),
    );
    expect((await s.read('invoices', 'P1'))['amountPaid'], 1000);

    await tap(tester, find.text('Bank').last);
    await tap(tester, find.byKey(const Key('slip-wrong')));
    expect(
      find.textContaining('You then owe Gupta Traders ₹17,000.50'),
      findsOneWidget,
    );
    await tap(tester, find.text('The person'));
    expect(owed(tester), '₹17,000.50');
    expect((await s.read('invoices', 'P1'))['amountPaid'], 0);
    expect((await s.read('khata', 'gupta'))['oldLeft'], 12000.5);
  });

  testWidgets('its statement is about them', (tester) async {
    final s = await shop();
    await s.show(tester, page);
    // Nobody asks a supplier for money, and nobody sends them the page.
    expect(find.text('Remind'), findsNothing);
    expect(find.text('Send page'), findsNothing);
    await tap(tester, find.byTooltip('More'));
    await tap(tester, find.text('Statement on paper'));
    expect(s.opened.last, (AppRoutes.vendorStatement, 'gupta'));
  });

  testWidgets('is shut for a helper who may not see what goods cost', (
    tester,
  ) async {
    final s = await shop(of: KhataShop(user: withRole('staff')));
    await s.show(tester, page);
    expect(find.text('You may not see this'), findsOneWidget);
    expect(find.textContaining('5,000'), findsNothing);
  });

  testWidgets('fits, small and big, by day and by night', (tester) async {
    for (final (width, text, dark, desk) in [
      (360.0, 1.0, false, false),
      (360.0, 1.3, true, false),
      (360.0, 2.0, false, false),
      (1028.0, 1.0, false, true),
      (1216.0, 1.0, true, true),
      (1696.0, 1.0, false, true),
    ]) {
      final s = await shop();
      await s.show(
        tester,
        desk ? const DeskScope(menu: true, child: page) : page,
        width: width,
        height: 740,
        text: text,
        dark: dark,
      );
      expect(tester.takeException(), isNull, reason: '$width $text');
    }
  });

  group('the page of the supplier', () {
    Future<PeopleShop> open(
      WidgetTester tester, {
      double width = 390,
      PeopleShop? of,
    }) async {
      final store = ExactFirestore();
      final people = of ?? PeopleShop();
      final vendor = people.vendors.list.first;
      await store
          .collection('companies')
          .doc('c1')
          .collection('khata')
          .doc(vendor.id)
          .set({'side': 'supplier', 'old': 800.25, 'oldLeft': 800.25});
      final khatas = KhataProvider(
        serviceFor: (id) => KhataService(companyId: id, firestore: store),
      );
      addTearDown(khatas.dispose);
      await people.show(
        tester,
        ChangeNotifierProvider<KhataProvider>.value(
          value: khatas,
          child: VendorDetailScreen(vendor: vendor),
        ),
        width: width,
        height: 2400,
      );
      // Only now: the shop above has just laid out what is stored on the device.
      khatas.initialize(companyId: 'c1', userId: 'u1', userName: 'Owner');
      await tester.pumpAndSettle();
      return people;
    }

    testWidgets('says what is owed with the old balance, and opens the khata', (
      tester,
    ) async {
      final shop = await open(tester);
      final vendor = shop.vendors.list.first;
      final unpaid = shop.bills
          .where((b) => b.vendorId == vendor.id)
          .fold(0.0, (sum, b) => sum + b.outstanding);
      expect(unpaid, greaterThan(0));
      expect(
        find.text(Money.short('₹', unpaid + 800.25)),
        findsOneWidget,
        reason: 'unpaid $unpaid',
      );
      await tap(tester, find.text('You owe'));
      expect(shop.opened.last, (AppRoutes.vendorKhata, vendor.id));
    });

    testWidgets('is hidden while something is owed, and comes back', (
      tester,
    ) async {
      final people = PeopleShop();
      final konkan = people.vendors.list.first;
      Future<void> open() => people.show(
        tester,
        VendorDetailScreen(vendor: people.vendors.list.first),
      );
      await open();
      await tap(tester, find.byTooltip('More'));
      await tap(tester, find.text('Delete supplier'));
      expect(
        find.textContaining('You still owe ${konkan.name}'),
        findsOneWidget,
      );
      await tap(tester, find.text('Hide'));
      expect(people.vendors.list.first.isActive, isFalse);
      expect(people.vendors.deleted, isEmpty);

      // The list leaves them out until somebody types the name.
      await people.show(tester, const VendorListScreen());
      expect(find.text(konkan.name), findsNothing);
      await tester.enterText(find.byType(TextField), 'konk');
      await tester.pumpAndSettle();
      expect(find.text(konkan.name), findsOneWidget);
      expect(find.text('Hidden'), findsOneWidget);

      await open();
      expect(find.text('Hidden'), findsOneWidget);
      await tap(tester, find.byTooltip('More'));
      expect(find.text('Delete supplier'), findsNothing);
      await tap(tester, find.text('Bring them back'));
      expect(people.vendors.list.first.isActive, isTrue);
      expect(find.text('Hidden'), findsNothing);
    });

    testWidgets('says nothing about money to a helper without the costs', (
      tester,
    ) async {
      final user = helper({
        AppPermissions.viewVendors: true,
        AppPermissions.viewInvoices: true,
        AppPermissions.createInvoices: true,
        AppPermissions.viewProducts: true,
        AppPermissions.viewCosts: false,
      });
      for (final width in [390.0, 1440.0]) {
        await open(
          tester,
          width: width,
          of: PeopleShop(user: user),
        );
        for (final words in ['You owe', 'New bill', 'Pay']) {
          expect(find.text(words), findsNothing, reason: '$width $words');
        }
        expect(find.textContaining('₹'), findsNothing, reason: '$width');
      }
    });
  });
}
