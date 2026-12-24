import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/config/feature_map.dart';
import 'package:stock_management/models/company_model.dart';
import 'package:stock_management/models/company_plan_model.dart';
import 'package:stock_management/providers/super_admin_provider.dart';
import 'package:stock_management/screens/super_admin/super_admin_company_screen.dart';
import 'package:stock_management/screens/super_admin/super_admin_shell.dart';
import 'package:stock_management/widgets/record_card.dart';

import 'super_admin_platform.dart';

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 250));
  }
}

/// A platform whose list of users is refused by the server.
class _NoUsers extends PretendPlatform {
  @override
  Stream<List<Map<String, dynamic>>> getAllUsersGlobal({int? limit}) =>
      Stream.error(Exception('permission-denied'));
}

/// A platform whose companies did not load.
class _NoCompanies extends PretendPlatform {
  @override
  Stream<Never> watchCompanies() =>
      Stream.error(Exception('permission-denied'));
}

/// A feature whose records are refused once, and come the second time.
class _RefusedOnce extends PretendPlatform {
  int _asked = 0;

  @override
  Stream<List<Map<String, dynamic>>> watchCompanyCollection(
    String companyId,
    String name, {
    int limit = 200,
  }) => _asked++ == 0
      ? Stream.error(Exception('unavailable'))
      : super.watchCompanyCollection(companyId, name, limit: limit);
}

/// One company with nothing wrong, as far as anybody can tell.
class _OneCompany extends PretendPlatform {
  _OneCompany() : super(companies: [platformCompanies().first]);

  @override
  Future<CompanyStats> companyStats(String companyId) async {
    if (uncountable.contains(companyId)) throw StateError('denied');
    return const CompanyStats(users: 1, products: 1);
  }
}

/// Two hundred bills, which is as many as the console reads.
class _ManyBills extends PretendPlatform {
  @override
  Stream<List<Map<String, dynamic>>> watchCompanyInvoices(
    String companyId, {
    int? limit,
  }) => Stream.value([
    for (var i = 0; i < 200; i++)
      {
        'id': 'i$i',
        'invoiceNumber': 'INV-$i',
        'customerName': i == 7 ? 'Cafe Aroma' : 'Customer $i',
        'grandTotal': i,
        'status': 'paid',
      },
  ]);
}

/// The name a feature has in the app today.
String _feature(String id) => FeatureMap.getById(id)!.label;

void main() {
  late String? copied;

  setUp(() {
    copied = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'Clipboard.setData') {
            copied = (call.arguments as Map)['text'] as String;
          }
          return null;
        });
  });

  tearDown(
    () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null),
  );

  Future<void> openPage(
    WidgetTester tester,
    String page, {
    PretendPlatform? platform,
  }) async {
    screenOf(tester, const Size(520, 4000));
    final provider = await platformAdmin(platform ?? PretendPlatform());
    await tester.pumpWidget(consoleApp(provider, const SuperAdminShell()));
    await _settle(tester);
    if (page != 'Overview') {
      await tester.tap(find.text(page).last);
      await _settle(tester);
    }
  }

  Future<SuperAdminProvider> openCompany(
    WidgetTester tester, {
    PretendPlatform? platform,
    String? tab,
  }) async {
    screenOf(tester, const Size(520, 4000));
    final provider = await platformAdmin(platform ?? PretendPlatform());
    await tester.pumpWidget(
      consoleApp(
        provider,
        SuperAdminCompanyScreen(company: provider.companies.first),
      ),
    );
    await _settle(tester);
    if (tab != null) {
      final label = find.descendant(
        of: find.byType(TabBar),
        matching: find.text(tab),
      );
      await tester.ensureVisible(label);
      await _settle(tester);
      await tester.tap(label);
      await _settle(tester);
    }
    return provider;
  }

  /// The names on the cards, from top to bottom.
  List<String> cards(WidgetTester tester) => [
    for (final card in tester.widgetList<RecordCard>(find.byType(RecordCard)))
      card.title,
  ];

  Future<void> search(WidgetTester tester, String words) async {
    await tester.enterText(find.byType(TextField), words);
    await _settle(tester);
  }

  /// A chip may be pushed out at the side.
  Future<void> tapChip(WidgetTester tester, String label) async {
    final chip = find.widgetWithText(ChoiceChip, label);
    await tester.ensureVisible(chip);
    await _settle(tester);
    await tester.tap(chip);
    await _settle(tester);
  }

  group('Companies', () {
    testWidgets('a card says in words what a company holds', (tester) async {
      await openPage(tester, 'Companies');
      expect(
        find.text('3 people, 248 products, 100 bills, 19 orders'),
        findsOneWidget,
      );
      expect(
        find.text('1 person, 0 products, 0 bills, 0 orders'),
        findsNWidgets(2),
      );
      expect(find.text('Since 24 Dec 2026'), findsOneWidget);
      // The name of the owner, and not the id of an account.
      expect(find.text('Asha Kulkarni'), findsOneWidget);
      expect(find.textContaining('missing-owner'), findsNothing);
      // One state, one word, and no capitals.
      expect(find.text('Stopped'), findsOneWidget);
      expect(find.text('Plan past due'), findsOneWidget);
      expect(find.text('On trial'), findsOneWidget);
    });

    testWidgets('a count that is not known is never a zero', (tester) async {
      await openPage(
        tester,
        'Companies',
        platform: PretendPlatform()..uncountable = {'c1'},
      );
      expect(find.text('Could not be counted'), findsOneWidget);
      expect(
        find.text('People not known, 30 products, 51 bills, 0 orders'),
        findsOneWidget,
      );

      await tester.tap(find.byTooltip('More'));
      await _settle(tester);
      await tester.tap(find.text('Copy this list'));
      await _settle(tester);
      final rows = copied!.trim().split('\n');
      expect(
        rows.first,
        'Company\tId\tStatus\tPlan\tUsers\tProducts\tInvoices\tCreated',
      );
      expect(
        rows[1],
        'Gupta General Store\tc1\tActive\tStarter\t\t\t\t2026-12-24',
      );
      expect(
        rows[3],
        'Rangoli Textiles\tc3\tActive\tPro\t\t30\t51\t2026-10-12',
      );
      expect(rows, hasLength(6));
    });

    testWidgets('are found by name, id, code, owner id and owner', (
      tester,
    ) async {
      await openPage(tester, 'Companies');
      for (final (words, found) in [
        ('gupta', ['Gupta General Store']),
        ('c4', ['Sai Medical & General']),
        ('9cs662', ['Gupta General Store']),
        ('missing-owner', ['Rangoli Textiles']),
        ('asha kul', ['Gupta General Store']),
        ('ravi@example', ['Sai Medical & General']),
      ]) {
        await search(tester, words);
        expect(cards(tester), found, reason: words);
      }
      await search(tester, 'nothing like it');
      expect(find.text('Nothing found'), findsOneWidget);
    });

    testWidgets('are filtered by state and by plan', (tester) async {
      await openPage(tester, 'Companies');
      expect(find.text('5 companies, newest first'), findsOneWidget);
      await tapChip(tester, 'Deleted (1)');
      expect(cards(tester), ['Old Shop']);
      expect(find.text('1 company, newest first'), findsOneWidget);
      // The same chip again lets go of the filter.
      await tapChip(tester, 'Deleted (1)');
      expect(cards(tester), hasLength(5));
      await tapChip(tester, 'Growth (1)');
      expect(cards(tester), [longCompanyName]);
      await tapChip(tester, 'Any plan');
      expect(cards(tester), hasLength(5));
    });

    testWidgets('are sorted in every way they could be before', (tester) async {
      await openPage(tester, 'Companies');
      for (final (label, first, said) in [
        ('Name, A to Z', 'Gupta General Store', 'by name'),
        ('Most people', longCompanyName, 'most people first'),
        ('Most products', longCompanyName, 'most products first'),
        ('Most bills', longCompanyName, 'most bills first'),
        ('Newest first', 'Gupta General Store', 'newest first'),
      ]) {
        await tester.tap(find.byTooltip('Sort'));
        await _settle(tester);
        await tester.tap(find.text(label));
        await _settle(tester);
        expect(cards(tester).first, first, reason: label);
        expect(find.text('5 companies, $said'), findsOneWidget);
      }
    });

    testWidgets('say when they did not load', (tester) async {
      await openPage(tester, 'Companies', platform: _NoCompanies());
      expect(find.text('This did not load'), findsOneWidget);
      expect(find.text('No companies yet'), findsNothing);
    });
  });

  testWidgets('a screen reader hears which companies are chosen', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await openPage(tester, 'Companies');
    final card = find.bySemanticsLabel(RegExp('Gupta General Store'));
    expect(tester.getSemantics(card), isNot(isSemantics(isSelected: true)));
    await tester.longPress(find.text('Gupta General Store'));
    await _settle(tester);
    expect(
      tester.getSemantics(card),
      isSemantics(isButton: true, isSelected: true, hasTapAction: true),
    );
    expect(
      tester.getSemantics(
        find.bySemanticsLabel(RegExp('Sai Medical & General')),
      ),
      isSemantics(isButton: true, isSelected: false, hasTapAction: true),
    );
    // And every page in the bar is one button with its name.
    for (final page in ConsolePage.values) {
      expect(
        tester.getSemantics(find.bySemanticsLabel(page.label).last),
        isSemantics(
          isButton: true,
          hasTapAction: true,
          isSelected: page == ConsolePage.companies,
        ),
        reason: page.label,
      );
    }
    semantics.dispose();
  });

  group('Overview', () {
    testWidgets('counts everything on the platform', (tester) async {
      await openPage(tester, 'Overview');
      // 3 + 1,23,456 + not known + 1 + 1
      expect(find.text('1,23,461'), findsOneWidget);
      expect(find.text('9,87,932'), findsOneWidget);
      expect(find.text('77,796'), findsOneWidget);
      for (final trouble in [
        'Stopped',
        'Deleted, but the data is still here',
        'Plan past due',
        'Trial is over',
        'At a limit of the plan',
        'Never used',
      ]) {
        expect(find.text(trouble), findsWidgets, reason: trouble);
      }
      expect(find.textContaining('Counted so far'), findsNothing);
      expect(
        find.textContaining('The people of 1 company could not be counted'),
        findsOneWidget,
      );
    });

    testWidgets('does not call an unread company empty', (tester) async {
      await openPage(
        tester,
        'Overview',
        platform: PretendPlatform()..uncountable = {'c4', 'c5'},
      );
      expect(find.text('Never used'), findsNothing);
      expect(
        find.textContaining('2 companies could not be counted'),
        findsOneWidget,
      );
    });

    testWidgets('does not say "0 companies" when none were read', (
      tester,
    ) async {
      await openPage(tester, 'Overview', platform: _NoCompanies());
      expect(find.text('This did not load'), findsOneWidget);
      expect(find.text('companies'), findsNothing);
    });

    testWidgets('gives an all-clear only when everything was counted', (
      tester,
    ) async {
      await openPage(tester, 'Overview', platform: _OneCompany());
      expect(find.textContaining('Nothing to do here.'), findsOneWidget);
      expect(find.text('person'), findsOneWidget);
      await tester.tap(find.text('Plans'));
      await _settle(tester);
      expect(find.textContaining('Nothing to decide.'), findsOneWidget);
    });

    testWidgets('says when it could not count a company', (tester) async {
      await openPage(
        tester,
        'Overview',
        platform: _OneCompany()..uncountable = {'c1'},
      );
      const unsure = 'Nothing found, but some companies could not be counted.';
      expect(find.textContaining('Nothing to do here.'), findsNothing);
      expect(find.text(unsure), findsOneWidget);
      await tester.tap(find.text('Plans'));
      await _settle(tester);
      expect(find.textContaining('Nothing to decide.'), findsNothing);
      expect(find.text(unsure), findsOneWidget);
    });

    testWidgets('leads to the list and to a new company', (tester) async {
      await openPage(tester, 'Overview');
      await tester.tap(find.text('Never used'));
      await _settle(tester);
      expect(find.text('5 companies, newest first'), findsOneWidget);

      await tester.tap(find.text('Overview'));
      await _settle(tester);
      await tester.tap(find.text('Rangoli Textiles'));
      await _settle(tester);
      expect(find.byType(SuperAdminCompanyScreen), findsOneWidget);
    });
  });

  group('Users', () {
    testWidgets('are found, filtered and copied', (tester) async {
      await openPage(tester, 'Users');
      expect(find.text('4 users, newest first'), findsOneWidget);
      expect(find.text('$longCompanyName, in 2 companies'), findsOneWidget);
      expect(find.text('No company'), findsOneWidget);

      await tapChip(tester, 'Staff (2)');
      expect(cards(tester), ['No name', 'Ravi Menon']);
      await tapChip(tester, 'All (4)');
      await search(tester, 'old shop');
      expect(cards(tester), ['Ravi Menon']);

      await tester.tap(find.byTooltip('Copy this list'));
      await _settle(tester);
      expect(copied!.trim().split('\n'), [
        'Name\tEmail\tUid\tRole\tCompany\tCompany id',
        'Ravi Menon\travi@example.test\tu4\tstaff\tOld Shop\tgone',
      ]);
    });

    testWidgets('open everything that is stored about them', (tester) async {
      await openPage(tester, 'Users');
      await tester.tap(find.text('Asha Kulkarni'));
      await _settle(tester);
      expect(find.text('companyId'), findsOneWidget);
      expect(find.byTooltip('Copy document id'), findsOneWidget);
    });
  });

  group('Audit', () {
    testWidgets('says in words what was done, and to whom', (tester) async {
      await openPage(tester, 'Audit');
      expect(find.text('Today'), findsOneWidget);
      expect(find.text('Yesterday'), findsOneWidget);
      expect(find.text('Plan changed'), findsOneWidget);
      expect(find.text('Deleted forever'), findsOneWidget);
      expect(find.text('plan.set'), findsNothing);
      expect(find.text('10:04 AM'), findsNWidgets(4));

      await tapChip(tester, 'Looked inside (1)');
      expect(cards(tester), [longCompanyName]);
      await tapChip(tester, 'All (4)');

      // By the words on the card, and still by the stored name.
      await search(tester, 'plan changed');
      expect(cards(tester), ['Gupta General Store']);
      await search(tester, 'company.purge');
      expect(cards(tester), ['Old Shop']);
      await search(tester, 'platform.administrator');
      expect(cards(tester), hasLength(4));

      // The stored name is on the page behind the card.
      await tester.tap(find.text('Old Shop'));
      await _settle(tester);
      expect(find.text('company.purge'), findsWidgets);
    });
  });

  group('Health', () {
    testWidgets('finds what is wrong, and shows where on a tap', (
      tester,
    ) async {
      await openPage(tester, 'Health');
      expect(find.text('6 problems found'), findsOneWidget);
      expect(find.text('ravi@example.test, company id gone'), findsNothing);
      await tester.tap(find.text('Users of a company that is gone'));
      await _settle(tester);
      expect(find.text('ravi@example.test, company id gone'), findsOneWidget);
      await tester.tap(find.text('Two companies with one code'));
      await _settle(tester);
      expect(
        find.text('8WSH2S: $longCompanyName, Rangoli Textiles'),
        findsOneWidget,
      );
    });

    testWidgets('does not call users fine that it could not read', (
      tester,
    ) async {
      await openPage(tester, 'Health', platform: _NoUsers());
      expect(find.textContaining('3 checks could not run'), findsOneWidget);
      expect(find.textContaining('Not checked.'), findsNWidgets(3));
      expect(find.text('Nothing found.'), findsNothing);
    });
  });

  group('Plans', () {
    testWidgets('what a plan does not have is one line until it is opened', (
      tester,
    ) async {
      await openPage(tester, 'Plans');
      final locked = PlanCatalog.starter.lockedFeatures;
      final line = find.text('${locked.length} features are locked');
      expect(line, findsOneWidget);
      expect(find.text(_feature('serials')), findsNothing);
      await tester.tap(line);
      await _settle(tester);
      for (final id in locked) {
        expect(find.text(_feature(id)), findsOneWidget, reason: id);
      }
      // It opened the line, and not the editor of the plan.
      expect(find.text('Edit Starter'), findsNothing);
      await tester.tap(line);
      await _settle(tester);
      expect(find.text(_feature('serials')), findsNothing);
    });

    testWidgets('shows prices, limits and how much of them is used', (
      tester,
    ) async {
      await openPage(tester, 'Plans');
      expect(find.text('₹999 a month, free now'), findsOneWidget);
      expect(find.text('20,000'), findsOneWidget);
      expect(find.text('No limits'), findsOneWidget);
      expect(find.text('Needs a decision (2)'), findsOneWidget);
      expect(find.text('All companies (5)'), findsOneWidget);
      // Its own limit of 5 people counts, and not the 3 of the plan.
      expect(find.text('3 of 5'), findsOneWidget);
      expect(find.text('248 of 250, almost full'), findsOneWidget);
      expect(find.text('9,87,654 of 2,000, full'), findsNWidgets(2));
      // Rangoli did not say how many people it has. That is not nobody.
      expect(find.text('Not known, limit 50'), findsNWidgets(2));
      expect(find.text('0 of 50'), findsNothing);
      expect(find.text('250 of 1,000'), findsOneWidget);
    });
  });

  group('a company', () {
    testWidgets('has its ids, with a button to copy them', (tester) async {
      await openCompany(tester);
      expect(find.text('Asha Kulkarni\nasha@gupta-store.test'), findsOneWidget);
      for (final (button, value) in [
        ('Copy company code', '9CS662'),
        ('Copy company id', 'c1'),
        ('Copy owner id', 'u1'),
      ]) {
        await tester.tap(find.byTooltip(button));
        await _settle(tester);
        expect(copied, value, reason: button);
      }
    });

    testWidgets('shows every count', (tester) async {
      await openCompany(tester);
      for (final (name, count) in [
        ('Users', '3'),
        ('Roles', '5'),
        ('Products', '248'),
        ('Invoices', '12,34,567'),
        ('Stock changes', '2,350'),
        ('Suppliers', '9'),
        ('In other features', '91'),
      ]) {
        expect(
          find.ancestor(of: find.text(name), matching: find.byType(Column)),
          findsWidgets,
          reason: name,
        );
        expect(find.text(count), findsWidgets, reason: name);
      }
      expect(
        find.text(
          '${PlanLimitKeys.labelOf(PlanLimitKeys.users)}: 5\n'
          '${PlanLimitKeys.labelOf(PlanLimitKeys.invoices)}: no limit',
        ),
        findsOneWidget,
      );
      expect(find.text('Asked for two more people'), findsOneWidget);
    });

    testWidgets('an order has the number the company knows', (tester) async {
      await openCompany(tester, tab: 'Sales orders');
      expect(find.text('Cafe Aroma'), findsOneWidget);
      expect(find.text('SO-ABCDEF'), findsOneWidget);
      expect(find.text('₹2,708'), findsOneWidget);
      expect(find.text('Confirmed'), findsOneWidget);
    });

    testWidgets('a bill is found by what its card says', (tester) async {
      await openCompany(tester, tab: 'Invoices');
      expect(find.text('₹1,25,000.50'), findsOneWidget);
      await search(tester, 'part paid');
      expect(cards(tester), ['Cafe Aroma']);
      await tester.tap(find.byTooltip('Copy this list'));
      await _settle(tester);
      expect(copied!.trim().split('\n'), [
        'Id\tTitle\tDetail',
        'i1\tCafe Aroma\t'
            'INV-0051 · 24 Dec 2026, 04:30 PM · ₹1,25,000.50 · Part paid',
      ]);
    });

    testWidgets('says that there may be more bills than it reads', (
      tester,
    ) async {
      await openCompany(tester, platform: _ManyBills(), tab: 'Invoices');
      expect(find.text('The newest 200 invoices'), findsOneWidget);
      await search(tester, 'cafe');
      expect(find.text('1 invoice, among the newest 200'), findsOneWidget);
    });

    testWidgets('goes back from a feature to the list of features', (
      tester,
    ) async {
      await openCompany(tester, tab: 'Features');
      expect(find.text('3 of 15 other features in use'), findsOneWidget);
      // By the names they have in the app, and not by how they are stored.
      for (final unused in [
        'boms',
        'serials',
        'transferOrders',
        'requisitions',
        'recurringInvoices',
        'priceLists',
        'landedCosts',
        'shipments',
        'registerSessions',
        'commissions',
        'serviceJobs',
        'jobWork',
      ]) {
        expect(find.text(_feature(unused)), findsOneWidget, reason: unused);
      }
      await tester.tap(find.text(_feature('expenses')));
      await _settle(tester);
      expect(find.text('Shop rent'), findsOneWidget);
      expect(find.text('₹12,000'), findsOneWidget);
      // The button used to do nothing.
      await tester.tap(find.byTooltip('Back to the features'));
      await tester.pump();
      expect(find.text('Shop rent'), findsNothing);
      expect(find.text('3 of 15 other features in use'), findsOneWidget);
    });

    testWidgets('asks again for records that did not load', (tester) async {
      // The button used to do nothing.
      await openCompany(tester, platform: _RefusedOnce(), tab: 'Features');
      await tester.tap(find.text(_feature('expenses')));
      await _settle(tester);
      expect(find.text('This did not load'), findsOneWidget);
      await tester.tap(find.text('Try again'));
      await _settle(tester);
      expect(find.text('This did not load'), findsNothing);
      expect(find.text('Shop rent'), findsOneWidget);
    });

    testWidgets('shows every saved setting, also the ones in a group', (
      tester,
    ) async {
      await openCompany(tester, tab: 'Settings');
      expect(find.text('4 saved settings'), findsOneWidget);
      expect(find.text('Main Store, Godown'), findsOneWidget);
      expect(find.text('defaultPaymentTermsDays'), findsNothing);
      await tester.tap(find.text('billing'));
      await _settle(tester);
      expect(find.text('defaultPaymentTermsDays'), findsOneWidget);
    });
  });
}
