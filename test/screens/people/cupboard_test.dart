import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:stock_management/config/permissions.dart';
import 'package:stock_management/models/commission_plan_model.dart';
import 'package:stock_management/models/price_list_model.dart';
import 'package:stock_management/models/user_model.dart';
import 'package:stock_management/providers/auth_provider.dart';
import 'package:stock_management/screens/commissions/commission_statement_screen.dart';
import 'package:stock_management/screens/jobwork/create_job_work_screen.dart';
import 'package:stock_management/screens/jobwork/job_work_detail_screen.dart';
import 'package:stock_management/screens/pricing/price_list_editor_screen.dart';
import 'package:stock_management/screens/search/global_search_screen.dart';

import '../../helpers/firebase_test_setup.dart';
import '../../helpers/screen_shots.dart';
import '../inside/make_test_app.dart';
import '../inside/money_test_app.dart';
import '../inside/people_test_app.dart' show PeopleShop;

/// What goods cost, and what is earned with them, lies in the owner's cupboard.
/// Each page here is looked at by a helper who may do everything else, and by the
/// owner, or a page that says nothing at all would pass.

UserModel _helper() => testOwner().copyWith(
  role: 'staff',
  roleId: 'manager',
  permissions: {...AppPermissions.allTrue(), AppPermissions.viewCosts: false},
);

class _As extends AuthProvider {
  _As(this.user);
  final UserModel user;
  @override
  UserModel? get currentUser => user;
}

/// [page] for the helper, in a shop whose pages were made for the owner.
Widget _forHelper(Widget page) => ChangeNotifierProvider<AuthProvider>(
  create: (_) => _As(_helper()),
  child: page,
);

const _sizes = [Size(390, 2400), Size(1280, 1000)];

void main() {
  setUpAll(() async {
    await setupFirebaseForTests();
    await loadAppFonts();
  });

  testWidgets('job work asks for the parts, not for what they cost', (
    tester,
  ) async {
    for (final size in _sizes) {
      for (final sees in [false, true]) {
        final app = MakeTestApp(
          jobs: [job('a', back: 20, used: 40)],
          user: sees ? null : _helper(),
        );
        await app.pump(tester, const CreateJobWorkScreen(), size: size);
        expect(
          find.text('Each one will cost you'),
          sees ? findsOneWidget : findsNothing,
          reason: '$size',
        );
        expect(find.text('Save job'), findsOneWidget);
      }
    }
  });

  testWidgets('and says how many came back, not at what price', (tester) async {
    final app = MakeTestApp(
      jobs: [job('a', back: 20, used: 40)],
      user: _helper(),
    );
    await app.pump(tester, const JobWorkDetailScreen(orderId: 'a'));
    await tester.tap(find.text('Goods came back').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Put in stock'));
    await tester.pumpAndSettle();
    expect(find.text('30 came back.'), findsOneWidget);
  });

  testWidgets('a price worked out from the cost is the owner’s', (
    tester,
  ) async {
    PriceListModel list() => PriceListModel(
      id: 'l',
      name: 'Shopkeeper rate',
      entries: const [
        PriceListEntry(
          productId: 'tea',
          productName: 'Tea',
          mode: PriceListMode.marginOverCost,
          value: 30,
        ),
        PriceListEntry(productId: 'salt', productName: 'Salt', value: 7),
      ],
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    );
    for (final size in _sizes) {
      final page = PriceListEditorScreen(list: list());
      await MoneyShop().show(tester, _forHelper(page), size: size);
      expect(find.textContaining('30'), findsNothing, reason: '$size');
      expect(
        find.textContaining(
          RegExp('The owner set this price|Set by the owner'),
        ),
        findsOneWidget,
      );
      // The other row can be changed, but not into one of these.
      final how = find.byType(DropdownButtonFormField<PriceListMode>);
      expect(how, findsOneWidget);
      await tester.ensureVisible(how);
      await tester.tap(how);
      await tester.pumpAndSettle();
      expect(find.text('Fixed price'), findsWidgets);
      expect(find.text('Margin over cost'), findsNothing);
      await tester.tap(find.text('Fixed price').last);
      await tester.pumpAndSettle();

      await MoneyShop().show(tester, page, size: size);
      expect(
        find.byType(DropdownButtonFormField<PriceListMode>),
        findsNWidgets(2),
      );
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('a commission on profit does not say the profit', (tester) async {
    for (final size in _sizes) {
      for (final sees in [false, true]) {
        final shop = MoneyShop();
        shop.plans = [
          for (final plan in shop.plans)
            plan.copyWith(basis: CommissionBasis.margin),
        ];
        const page = CommissionStatementScreen();
        await shop.show(tester, sees ? page : _forHelper(page), size: size);
        expect(tester.takeException(), isNull);
        expect(
          find.text('Counted amount'),
          sees ? findsOneWidget : findsNothing,
          reason: '$size',
        );
        expect(
          find.textContaining(RegExp(r'counted ₹')),
          sees && size.width > 1000 ? findsWidgets : findsNothing,
        );
      }
    }
  });

  testWidgets('search does not find the bills of suppliers', (tester) async {
    for (final sees in [false, true]) {
      final shop = PeopleShop(user: sees ? null : _helper());
      await shop.show(tester, const GlobalSearchScreen());
      await tester.enterText(find.byType(TextField).first, 'pur-0008');
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();
      expect(find.text('PUR-0008'), sees ? findsOneWidget : findsNothing);
      await tester.enterText(find.byType(TextField).first, 'inv-0003');
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();
      expect(find.text('INV-0003'), findsOneWidget);
    }
  });
}
