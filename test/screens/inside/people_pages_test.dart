import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:stock_management/config/desk_menu.dart';
import 'package:stock_management/config/permissions.dart';
import 'package:stock_management/config/routes.dart';
import 'package:stock_management/screens/home/home_sections.dart';
import 'package:stock_management/services/last_opened.dart';
import 'package:stock_management/models/company_plan_model.dart';
import 'package:stock_management/models/invoice_model.dart';
import 'package:stock_management/screens/about/about_screen.dart';
import 'package:stock_management/screens/audit/audit_log_screen.dart';
import 'package:stock_management/screens/company/company_switcher_screen.dart';
import 'package:stock_management/screens/customers/add_edit_customer_screen.dart';
import 'package:stock_management/screens/customers/customer_detail_screen.dart';
import 'package:stock_management/screens/customers/customer_list_screen.dart';
import 'package:stock_management/screens/features/all_features_screen.dart';
import 'package:stock_management/screens/help/help_screen.dart';
import 'package:stock_management/screens/legal/data_deletion_screen.dart';
import 'package:stock_management/screens/legal/support_screen.dart';
import 'package:stock_management/screens/notifications/notification_settings_screen.dart';
import 'package:stock_management/screens/notifications/notifications_screen.dart';
import 'package:stock_management/screens/profile/profile_screen.dart';
import 'package:stock_management/screens/search/global_search_screen.dart';
import 'package:stock_management/screens/vendors/add_edit_vendor_screen.dart';
import 'package:stock_management/screens/vendors/vendor_detail_screen.dart';
import 'package:stock_management/screens/vendors/vendor_list_screen.dart';
import 'package:stock_management/services/notification_engine.dart';
import 'package:stock_management/services/offline_queue_service.dart';
import 'package:stock_management/utils/json_timestamps.dart';
import 'package:stock_management/widgets/animations.dart';
import 'package:stock_management/widgets/app_list_row.dart';
import 'package:stock_management/widgets/form_section.dart';
import 'package:stock_management/widgets/record_card.dart';

import '../../helpers/firebase_test_setup.dart';
import '../../helpers/screen_shots.dart';
import 'people_test_app.dart';

/// Small and ordinary phones, by day and by night, with letters as they are and
/// as big as many people set them.
const _phones = [
  (320.0, 1.0, false),
  (320.0, 1.4, true),
  (390.0, 1.0, true),
  (390.0, 1.4, false),
];

/// Shows [page] on every phone, down to its end. Fails on anything that does
/// not fit, and on [words] that are not there at the top.
Future<void> _fits(
  WidgetTester tester,
  Widget Function(PeopleShop shop) page, {
  List<String> words = const [],
  Future<void> Function()? then,
}) async {
  for (final (width, text, dark) in _phones) {
    final shop = PeopleShop();
    await shop.show(tester, page(shop), width: width, text: text, dark: dark);
    for (final word in words) {
      expect(find.text(word), findsWidgets, reason: '$word at $width x$text');
    }
    await then?.call();
    expect(tester.takeException(), isNull, reason: '$width x$text');
    if (then == null) await _toEnd(tester);
    expect(tester.takeException(), isNull, reason: 'the end, $width x$text');
  }
}

Future<void> _toEnd(WidgetTester tester) async {
  for (final list in find.byType(Scrollable).evaluate().toList()) {
    final at = (list as StatefulElement).state as ScrollableState;
    if (!at.mounted || at.position.axis == Axis.horizontal) continue;
    // In steps, so that every row has been laid out once.
    while (at.mounted && at.position.extentAfter > 0) {
      at.position.jumpTo(at.position.pixels + 400);
      await tester.pumpAndSettle();
    }
  }
}

Future<void> _tap(WidgetTester tester, Finder what) async {
  await tester.ensureVisible(what.first);
  await tester.pumpAndSettle();
  await tester.tap(what.first);
  await tester.pumpAndSettle();
}

/// Waits until the big tick after a save is gone. It lies over the whole page.
Future<void> _afterTick(WidgetTester tester) async {
  await tester.pumpAndSettle();
  await tester.pump(const Duration(seconds: 3));
  await tester.pumpAndSettle();
}

Future<void> _search(WidgetTester tester, String words) async {
  await tester.enterText(find.byType(TextField).first, words);
  // It waits until the typing stops.
  await tester.pump(const Duration(milliseconds: 500));
  await tester.pumpAndSettle();
}

/// Goes on with the Tab key until the thing with [what] in it is chosen.
Future<void> _tabTo(WidgetTester tester, Finder what) async {
  for (var i = 0; i < 40; i++) {
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    final now = FocusManager.instance.primaryFocus!;
    if (now is FocusScopeNode) continue;
    final chosen = find.byElementPredicate((e) => e == now.context);
    if (find.descendant(of: chosen, matching: what).evaluate().isNotEmpty ||
        find.ancestor(of: chosen, matching: what).evaluate().isNotEmpty) {
      return;
    }
  }
  fail('the keyboard never came to $what');
}

void main() {
  setUpAll(() async {
    await setupFirebaseForTests();
    await loadAppFonts();
    PackageInfo.setMockInitialValues(
      appName: 'SmartShelfKart',
      packageName: 'app',
      version: '1.0.40',
      buildNumber: '45',
      buildSignature: '',
    );
  });

  group('fit small phones and big letters:', () {
    testWidgets('customers', (tester) async {
      await _fits(
        tester,
        (_) => const CustomerListScreen(),
        words: ['Customers (2)', 'Cafe Aroma', 'to pay', 'Add customer'],
      );
      for (final id in ['c1', 'c2', 'c3']) {
        await _fits(
          tester,
          (_) => CustomerDetailScreen(customerId: id),
          words: ['You gave', 'You got'],
        );
      }
      await _fits(
        tester,
        (shop) => AddEditCustomerScreen(customer: shop.customers.list[1]),
        words: ['Edit customer', 'Phone number', 'More about them'],
      );
    });

    testWidgets('suppliers', (tester) async {
      await _fits(
        tester,
        (_) => const VendorListScreen(),
        words: ['Suppliers (2)', 'Konkan Foods', 'Needs 1 day to bring'],
      );
      for (final at in [0, 1, 2]) {
        await _fits(
          tester,
          (shop) => VendorDetailScreen(vendor: shop.vendors.list[at]),
          words: ['Supplier'],
        );
      }
      await _fits(
        tester,
        (shop) => AddEditVendorScreen(vendor: shop.vendors.list[1]),
        words: ['Edit supplier', 'Who', 'Phone'],
      );
    });

    testWidgets('alerts, log, company and the small pages', (tester) async {
      await _fits(
        tester,
        (_) => const NotificationsScreen(),
        words: ['3 not read yet', 'Unread only', 'Today'],
      );
      await _fits(
        tester,
        (_) => const NotificationSettingsScreen(),
        words: ['Alert me about', 'How early to warn about expiry'],
      );
      // Switched off in super admin.
      addTearDown(() => PlanCatalog.offFeatures = const {});
      PlanCatalog.offFeatures = {'alerts'};
      await _fits(
        tester,
        (_) => const NotificationSettingsScreen(),
        words: ['The alerts are switched off for now.'],
        then: () async => expect(find.text('Alert me about'), findsNothing),
      );
      PlanCatalog.offFeatures = const {};
      await _fits(
        tester,
        (_) => const AuditLogScreen(),
        words: ['Today', 'Masala Chai 250g'],
        then: () => _tap(tester, find.text(longName)),
      );
      await _fits(
        tester,
        (_) => const CompanySwitcherScreen(),
        words: ['My Shop', 'You are here', 'DEMO42'],
      );
      await _fits(
        tester,
        (_) => const ProfileScreen(),
        words: ['About you', 'owner@shop.com'],
      );
      await _fits(
        tester,
        (_) => const AboutScreen(),
        words: ['SmartShelfKart', 'Version 1.0.40, build 45', 'Rate us'],
      );
      await _fits(
        tester,
        (_) => const SupportScreen(),
        words: ['Write an email'],
      );
      await _fits(tester, (_) => const DataDeletionScreen());
    });

    testWidgets('what search finds', (tester) async {
      await _fits(
        tester,
        (_) => const GlobalSearchScreen(),
        words: ['What are you looking for?'],
      );
      await _fits(
        tester,
        (_) => const GlobalSearchScreen(),
        then: () async {
          await _search(tester, 'm');
          expect(find.text('Mango Drink 1L'), findsWidgets);
          await _toEnd(tester);
        },
      );
    });
  });

  group('the audit log', () {
    testWidgets('loads when it is opened, and only once', (tester) async {
      final shop = PeopleShop();
      await shop.show(tester, const AuditLogScreen());
      expect(shop.log.asked, ['c1']);
      expect(find.text('INV-0051'), findsOneWidget);
      expect(find.text('Sold 3 things for ₹708, by the app'), findsOneWidget);

      // Opened again it is still listening, and does not ask again.
      await shop.show(tester, const AuditLogScreen());
      expect(shop.log.asked, ['c1']);
      expect(find.text('INV-0051'), findsOneWidget);

      // Nor is it asked for by somebody who may not see it.
      final staff = PeopleShop(
        user: testOwner().copyWith(
          role: 'staff',
          roleId: 'staff',
          permissions: {AppPermissions.viewAuditLog: false},
        ),
      );
      await staff.show(tester, const AuditLogScreen());
      expect(find.text('This room is closed'), findsOneWidget);
      expect(staff.log.asked, isEmpty);
    });

    testWidgets('says when it did not load, and tries again', (tester) async {
      final shop = PeopleShop()..log.fails = true;
      await shop.show(tester, const AuditLogScreen());
      expect(find.text('This did not load'), findsOneWidget);
      expect(find.text('Nothing yet'), findsNothing);

      // Still no internet.
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(shop.log.asked, hasLength(2));
      expect(find.text('This did not load'), findsOneWidget);

      shop.log.fails = false;
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(find.text('INV-0051'), findsOneWidget);
      expect(find.text('Try again'), findsNothing);
    });

    testWidgets('is found by the words on it and by its kinds', (tester) async {
      final shop = PeopleShop();
      await shop.show(tester, const AuditLogScreen());
      // It is stored as counter_sale.
      await _search(tester, 'Counter sale');
      expect(find.byType(RecordCard), findsOneWidget);
      expect(find.text('INV-0051'), findsOneWidget);
      await tester.tap(find.byTooltip('Clear search'));
      await tester.pumpAndSettle();

      // Each kind that can be chosen has something in it.
      for (final (kind, name) in [
        ('Bill', 'INV-0051'),
        ('Parcel', longName),
        ('Settings', 'New: 1 box = 24 pcs, for Snacks, by Asha Kulkarni'),
        ('Product', 'Masala Chai 250g'),
      ]) {
        await _tap(tester, find.widgetWithText(ChoiceChip, kind));
        expect(find.byType(RecordCard), findsOneWidget, reason: kind);
        expect(find.text(name), findsOneWidget);
      }
      expect(find.byType(ChoiceChip), findsNWidgets(5));

      expect(
        find.text('24 pcs came in at Main, by Asha Kulkarni'),
        findsOneWidget,
      );
      // What did not go into the sentence is behind the arrow.
      await _tap(tester, find.widgetWithText(ChoiceChip, 'Parcel'));
      await _tap(tester, find.text(longName));
      expect(find.text('Route'), findsOneWidget);
      // What comes to stand in its place is not open as well.
      await _tap(tester, find.widgetWithText(ChoiceChip, 'Product'));
      expect(find.text('Route'), findsNothing);
    });
  });

  group('one more shop', () {
    // While new shops come in by invitation, as they do when nobody has said anything.
    for (final (who, unknown, opened, asks) in [
      ('the owner of this one', false, {'c1'}, false),
      ('the owner, while nobody answers', true, {'c1'}, false),
      ('a helper', false, <String>{}, true),
    ]) {
      testWidgets('$who is asked for an invitation: $asks', (tester) async {
        final shop = PeopleShop();
        shop.auth
          ..opened = opened
          ..whoseIsUnknown = unknown;
        await shop.show(tester, const CompanySwitcherScreen(), width: 390);
        await _tap(tester, find.text('Open one more shop'));
        expect(find.text('Name of the shop'), findsOneWidget);
        expect(
          find.text('Your invitation'),
          asks ? findsOneWidget : findsNothing,
        );
      });
    }
  });

  group('search', () {
    testWidgets('works from the keyboard', (tester) async {
      final shop = PeopleShop();
      await shop.show(tester, const GlobalSearchScreen(), width: 1280);

      // Nothing found: the field keeps the keyboard, for another try.
      await _search(tester, 'zzzz');
      expect(find.text('Nothing found'), findsOneWidget);
      expect(
        FocusManager.instance.primaryFocus!.context!
            .findAncestorWidgetOfExactType<EditableText>(),
        isNotNull,
      );

      await _search(tester, 'konkan');
      await _tabTo(tester, find.text('Konkan Foods'));
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(shop.opened.single.$1, AppRoutes.vendorDetail);

      // Back, and away with the words: what was looked for stands there.
      tester.state<NavigatorState>(find.byType(Navigator)).pop();
      await tester.pumpAndSettle();
      await _tabTo(tester, find.byTooltip('Clear search'));
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.text('You looked for'), findsOneWidget);
      await _tabTo(tester, find.widgetWithText(ActionChip, 'konkan'));
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.text('Konkan Foods'), findsOneWidget);
    });

    testWidgets('finds pages, settings and the way out', (tester) async {
      final shop = PeopleShop();
      await shop.show(tester, const GlobalSearchScreen());
      await _search(tester, 'dark');
      expect(find.text('Pages (1)'), findsOneWidget);
      await _tap(tester, find.text('Theme'));
      expect(shop.opened.single.$1, AppRoutes.settingsAppearance);
      tester.state<NavigatorState>(find.byType(Navigator)).pop();
      await tester.pumpAndSettle();

      // It asks before it does, as in Settings.
      await _search(tester, 'logout');
      await _tap(tester, find.text('Log out'));
      expect(find.text('Log out?'), findsOneWidget);
      await _tap(tester, find.text('Cancel'));
      expect(shop.auth.calls, isEmpty);

      // Nothing is called so. Chiku thinks what it may be.
      await _search(tester, 'paper size');
      expect(find.text('Is it one of these?'), findsOneWidget);
      expect(find.text('Size of the words'), findsOneWidget);
    });

    testWidgets('shows what was open last before anything is typed', (
      tester,
    ) async {
      final shop = PeopleShop();
      final soap = goods('soap', 'Neem Soap');
      shop.products.debugLoad([soap]);
      await LastOpened.instance.load('c1');
      addTearDown(() => LastOpened.instance.load(''));
      LastOpened.instance
        ..opened(AppRoutes.vendorDetail, shop.vendors.vendors.first)
        ..opened(AppRoutes.productDetail, soap)
        // Deleted since then.
        ..opened(AppRoutes.customerDetail, 'nobody');
      await shop.show(tester, const GlobalSearchScreen());
      expect(find.text('Open again'), findsOneWidget);
      expect(find.text('Neem Soap'), findsOneWidget);
      expect(find.text(shop.vendors.vendors.first.name), findsOneWidget);
      // And six pages of every day.
      expect(find.byType(HomeActionCard), findsNWidgets(6));
      await _tap(tester, find.text('Neem Soap'));
      expect(shop.opened.single.$1, AppRoutes.productDetail);
    });

    testWidgets('builds only the rows in view, and says what is low', (
      tester,
    ) async {
      final shop = PeopleShop();
      shop.products.debugLoad([
        goods('low', 'Soap', left: 3),
        for (var i = 0; i < 100; i++) goods('$i', 'Soap $i'),
      ]);
      final spoken = tester.ensureSemantics();
      await shop.show(tester, const GlobalSearchScreen());
      await _search(tester, 'soap');
      await _tap(tester, find.widgetWithText(FilterChip, 'Products'));
      expect(find.text('Products (100)'), findsOneWidget);
      expect(find.textContaining('40 pcs').evaluate().length, lessThan(25));
      expect(find.bySemanticsLabel(RegExp('Low stock: 3 pcs')), findsOneWidget);
      spoken.dispose();
    });
  });

  group('alerts', () {
    testWidgets('say what is wrong after a long name, too', (tester) async {
      final shop = PeopleShop();
      await shop.show(tester, const NotificationsScreen(), width: 320);
      final title = find.text('$longName is running low');
      final paragraph = tester.renderObject(
        find.descendant(of: title, matching: find.byType(RichText)),
      );
      expect((paragraph as dynamic).didExceedMaxLines, isFalse);
      expect((tester.widget(title) as Text).maxLines, isNull);

      await _tap(tester, find.text('Mango Drink 1L is out of stock'));
      expect(shop.alerts.read, ['n2']);
      expect(shop.opened, isNotEmpty);
    });

    testWidgets('go away with a swipe, one of a hundred', (tester) async {
      final shop = PeopleShop();
      shop.alerts.list = [
        for (var i = 0; i < 100; i++)
          alert('n$i', AlertType.lowStock, 'Soap $i is running low'),
      ];
      await shop.show(tester, const NotificationsScreen());
      expect(find.text('What to buy').evaluate().length, lessThan(25));
      await tester.drag(
        find.text('Soap 1 is running low'),
        const Offset(-500, 0),
      );
      await tester.pumpAndSettle();
      expect(shop.alerts.deleted, ['n1']);
      expect(find.text('Soap 1 is running low'), findsNothing);
      expect(find.text('Soap 2 is running low'), findsOneWidget);
    });
  });

  testWidgets('a customer card keeps the number, and filters come off', (
    tester,
  ) async {
    final shop = PeopleShop();
    await shop.show(tester, const CustomerListScreen(), width: 320);
    expect(find.byType(RecordCard), findsNWidgets(2));
    await tester.tap(find.byTooltip('Filter'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ChoiceChip, 'Hidden'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Show customers'));
    await tester.pumpAndSettle();
    expect(find.byType(RecordCard), findsOneWidget);
    // The company's name alone takes the two lines there are.
    final facts = find.textContaining('9811100002');
    expect((tester.widget(facts) as Text).data, startsWith('9811100002'));
    await tester.tap(find.byTooltip('Take off'));
    await tester.pumpAndSettle();
    expect(find.byType(RecordCard), findsNWidgets(2));

    await tester.tap(find.text('Cafe Aroma'));
    await tester.pumpAndSettle();
    expect(shop.opened.single, (AppRoutes.customerDetail, 'c1'));
  });

  testWidgets('what is owed is the same above and on the bill', (tester) async {
    final shop = PeopleShop();
    await shop.show(
      tester,
      const CustomerDetailScreen(customerId: 'c1'),
      height: 1600,
    );
    // Under the page, and at the foot of its last column.
    expect(find.text('₹1,411.28'), findsOneWidget);
    expect(find.text('Bill INV-0003'), findsOneWidget);
    expect(find.text('1,411.28'), findsNWidgets(2));
    // Both of their bills, worked out and not taken from the customer.
    await tester.tap(find.text('Cafe Aroma'));
    await tester.pumpAndSettle();
    expect(find.text('₹4,119.28 on 2 bills'), findsOneWidget);

    await shop.show(
      tester,
      VendorDetailScreen(vendor: shop.vendors.list.first),
      height: 2400,
    );
    expect(find.text('₹8,537.40'), findsOneWidget);
    // On the paper under it, as the last thing that is left.
    expect(find.text('8,537.40'), findsWidgets);
    expect(find.text('2 things to ask them for'), findsOneWidget);
    // Low and finished are words, and no colour alone.
    expect(find.text('4 pcs left'), findsOneWidget);
    expect(find.text('Finished'), findsOneWidget);
  });

  testWidgets('All features finds a page by the name it had', (tester) async {
    final shop = PeopleShop();
    await shop.show(tester, const AllFeaturesScreen(), height: 1600);
    for (final (typed, page) in const [
      ('hold dashboard', 'Kept aside'),
      ('future sales', 'How long stock lasts'),
      ('bills of materials', 'Recipes'),
      ('ginti', 'Count stock'),
    ]) {
      await tester.enterText(find.byType(TextField), typed);
      await tester.pumpAndSettle();
      expect(find.textContaining(page), findsWidgets, reason: typed);
      expect(find.text('Nothing found'), findsNothing);
    }
    await tester.enterText(find.byType(TextField), 'zebra');
    await tester.pumpAndSettle();
    expect(find.text('Nothing found'), findsOneWidget);
  });

  testWidgets(
    'All features has the groups of the big menu, and a way to each',
    (tester) async {
      final shop = PeopleShop();
      await shop.show(tester, const AllFeaturesScreen(), height: 5000);
      final titles = [
        for (final (_, title, _, _) in DeskMenu.groupIds) title,
        'More',
      ];
      Finder chip(String title) => find.widgetWithText(ChoiceChip, title);
      Finder rows() => find.byType(AppListRow);
      for (final title in titles) {
        expect(chip(title), findsOneWidget, reason: title);
      }
      // Under each other in that order.
      final tops = [
        for (final title in titles) tester.getTopLeft(find.text(title).last).dy,
      ];
      expect(tops, [...tops]..sort());
      final all = rows().evaluate().length;

      await tester.ensureVisible(chip('Buy'));
      await tester.pumpAndSettle();
      await tester.tap(chip('Buy'));
      await tester.pumpAndSettle();
      expect(find.text('To buy'), findsOneWidget);
      expect(find.text('Suppliers'), findsOneWidget);
      expect(find.text('Expenses'), findsNothing);
      expect(rows().evaluate().length, lessThan(all / 4));

      // Whoever types looks through all of them, and what fits best is on top.
      await tester.enterText(find.byType(TextField), 'kharcha');
      await tester.pumpAndSettle();
      expect(find.text('Found'), findsOneWidget);
      expect(
        find.descendant(of: rows().first, matching: find.text('Expenses')),
        findsOneWidget,
      );
    },
  );

  testWidgets('a form without a name shows where it is missing', (
    tester,
  ) async {
    final shop = PeopleShop();
    for (final (page, wrong) in [
      (const AddEditCustomerScreen() as Widget, 'Write their name'),
      (const AddEditVendorScreen(), 'Name is required'),
    ]) {
      await shop.show(tester, page, width: 320, height: 600);
      await _tap(tester, find.byType(ShimmerButton));
      expect(find.text(wrong).hitTestable(), findsOneWidget);
    }
    expect(shop.customers.saved, isEmpty);

    // On a supplier a tap beside the form takes the red words away. It must
    // not build the form again, which would fade in from nothing.
    await tester.enterText(find.byType(TextFormField).at(1), '9820022222');
    final section = tester.element(find.byType(FormSection).first);
    await tester.tapAt(const Offset(160, 5));
    await tester.pumpAndSettle();
    expect(find.text('Name is required'), findsNothing);
    expect(tester.element(find.byType(FormSection).first), same(section));

    await tester.enterText(find.byType(TextFormField).first, 'Konkan Foods');
    await tester.pumpAndSettle();
    await _tap(tester, find.byType(ShimmerButton));
    await _afterTick(tester);
    expect(shop.vendors.saved.single.name, 'Konkan Foods');
    expect(shop.vendors.saved.single.phone, '9820022222');
  });

  testWidgets('the shop code is only for who may let people in', (
    tester,
  ) async {
    Future<PeopleShop> open(Map<String, bool> rights) async {
      final shop = PeopleShop(
        user: testOwner().copyWith(
          role: 'staff',
          roleId: 'cashier',
          permissions: rights,
        ),
      );
      await shop.show(tester, const CompanySwitcherScreen());
      return shop;
    }

    await open({AppPermissions.manageUsers: true});
    expect(find.text('DEMO42'), findsOneWidget);
    expect(find.byTooltip('Invite somebody'), findsOneWidget);

    await open({AppPermissions.manageUsers: false});
    expect(find.text('DEMO42'), findsNothing);
    expect(find.textContaining('shop code'), findsNothing);
    expect(find.byTooltip('Invite somebody'), findsNothing);
    // A role the owner named is called so, and not "Staff".
    expect(find.textContaining('Cashier at the counter'), findsOneWidget);
    expect(find.text('Staff'), findsNothing);
  });

  testWidgets('one reads the name of the own role on the own page', (
    tester,
  ) async {
    final shop = PeopleShop(
      user: testOwner().copyWith(role: 'staff', roleId: 'cashier'),
    );
    await shop.show(tester, const ProfileScreen());
    expect(find.textContaining('Cashier at the counter'), findsOneWidget);
    expect(find.text('Staff'), findsNothing);
  });

  testWidgets('deleting an account says what goes with it', (tester) async {
    final shop = PeopleShop(user: testOwner().copyWith(roleId: 'admin'));
    Future<void> ask() async {
      await shop.show(tester, const ProfileScreen(), height: 1200);
      await _tap(tester, find.text('Delete account'));
    }

    await ask();
    expect(find.textContaining('and with it My Shop'), findsOneWidget);

    // An admin of a shop somebody else opened.
    shop.auth.opened = {};
    await ask();
    expect(find.textContaining('stays as it is'), findsOneWidget);
    expect(find.textContaining('and with it'), findsNothing);
  });

  testWidgets('bills that never reached the shop are not lost in silence', (
    tester,
  ) async {
    for (final (width, text, dark) in _phones) {
      final shop = PeopleShop(
        user: testOwner().copyWith(
          companyId: '',
          companyName: '',
          role: 'staff',
          roleId: '',
          companyMemberships: const [],
        ),
      );
      // They sold without internet, and were removed before the phone had some.
      await shop.show(
        tester,
        const CompanySwitcherScreen(),
        width: width,
        text: text,
        dark: dark,
        stored: {
          OfflineQueueService.storageKey: jsonEncode([
            for (final (id, amount) in [('a1', 240.0), ('b2', 98765.5)])
              QueuedMutation(
                id: id,
                companyId: 'c1',
                operation: 'counterSale',
                payload: {
                  'invoice': documentToJson(
                    InvoiceModel(
                      id: id,
                      invoiceNumber: 'OFF-${id.toUpperCase()}',
                      customerId: '',
                      customerName: id == 'a1' ? '' : longName,
                      items: [
                        InvoiceItem(
                          productId: 'x',
                          productName: 'Masala Chai 250g',
                          quantity: 2,
                          unitPrice: amount / 2,
                        ),
                      ],
                      grandTotal: amount,
                      payments: [
                        if (id == 'a1')
                          PaymentRecord(
                            id: 'p',
                            amount: amount,
                            date: DateTime(2026, 12, 25),
                          ),
                      ],
                      invoiceDate: DateTime(2026, 12, 25, 9, 5),
                      dueDate: DateTime(2026, 12, 25),
                      createdAt: DateTime(2026, 12, 25),
                      updatedAt: DateTime(2026, 12, 25),
                    ).toMap(),
                  ),
                },
                createdAt: DateTime(2026, 12, 25),
              ).toMap(),
          ]),
        },
      );
      expect(tester.takeException(), isNull, reason: '$width x$text');
      expect(find.text('2 bills were not sent'), findsOneWidget);
      expect(find.text('₹98,765.50'), findsOneWidget);
      expect(find.textContaining('paid by Cash'), findsOneWidget);
      expect(find.textContaining('not paid yet'), findsOneWidget);
      await _toEnd(tester);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('the own name and password can be changed', (tester) async {
    final shop = PeopleShop();
    await shop.show(tester, const ProfileScreen(), width: 320);
    final name = find.byTooltip('Change your name');
    expect(tester.getSize(name).height, greaterThanOrEqualTo(44));
    await tester.tap(name);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Asha');
    await tester.tap(find.byTooltip('Save'));
    await _afterTick(tester);
    expect(shop.auth.calls, ['name Asha']);

    // Closed with something typed, and opened again: it starts empty.
    for (final again in [false, true]) {
      await _tap(tester, find.text('Change password'));
      await tester.enterText(find.byType(TextFormField).first, 'old-one');
      await tester.enterText(find.byType(TextFormField).at(1), 'new-one');
      if (!again) {
        await tester.tap(find.byTooltip('Close'));
        await tester.pumpAndSettle();
        expect(find.byType(TextFormField), findsNothing);
      }
    }
    await tester.enterText(find.byType(TextFormField).last, 'other');
    await _tap(tester, find.widgetWithText(ShimmerButton, 'Save'));
    expect(find.text('Passwords do not match'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField).last, 'new-one');
    await tester.pumpAndSettle();
    await _tap(tester, find.widgetWithText(ShimmerButton, 'Save'));
    expect(shop.auth.calls.last, 'password old-one new-one');
    expect(find.text('Password changed!'), findsOneWidget);
  });

  testWidgets('the code for new people fits and is copied', (tester) async {
    final copied = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied.add((call.arguments as Map)['text'] as String);
        }
        return null;
      },
    );
    for (final (width, text, dark) in _phones) {
      await PeopleShop().show(
        tester,
        const CompanySwitcherScreen(),
        width: width,
        text: text,
        dark: dark,
      );
      await tester.tap(find.byTooltip('Invite somebody'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('WMQ8W4'));
      await tester.pumpAndSettle();
    }
    expect(copied, List.filled(_phones.length, 'WMQ8W4'));
  });

  testWidgets('feedback can be written with the keyboard open', (tester) async {
    for (final (width, text, dark) in _phones) {
      await PeopleShop().show(
        tester,
        const HelpScreen(),
        width: width,
        height: 640,
        text: text,
        dark: dark,
      );
      await _toEnd(tester);
      await _tap(tester, find.text('Send feedback'));
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: '$width x$text');
      // Nothing written yet, so nothing is sent.
      await _tap(tester, find.widgetWithText(ShimmerButton, 'Send feedback'));
      expect(find.text('Write something first.'), findsOneWidget);
      tester.view.resetViewInsets();
    }
  });
}
