import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:stock_management/config/permissions.dart';
import 'package:stock_management/models/user_model.dart';
import 'package:stock_management/providers/auth_provider.dart';
import 'package:stock_management/utils/new_names.dart';

import '../helpers/firebase_test_setup.dart';
import '../helpers/pretend_shop.dart';

class _Helper extends PretendAuth {
  _Helper(this.rights);
  final Set<String> rights;

  @override
  UserModel? get currentUser => testOwner().copyWith(
    role: 'staff',
    roleId: 'helper',
    permissions: {
      for (final key in AppPermissions.allKeys) key: rights.contains(key),
    },
  );
}

void main() {
  setUpAll(setupFirebaseForTests);

  late PretendShop shop;
  late BuildContext page;

  Future<void> open(WidgetTester tester, {AuthProvider? person}) async {
    shop = await PretendShop.open(
      settings: {
        'companies': ['Britannia', 'Tata'],
        'locations': ['Shop'],
        'sizes': ['500 g'],
      },
    );
    await tester.pumpWidget(
      stillApp(
        providers: [
          ...shop.providers,
          if (person != null)
            ChangeNotifierProvider<AuthProvider>.value(value: person),
        ],
        child: Builder(
          builder: (context) {
            page = context;
            return const Scaffold();
          },
        ),
      ),
    );
  }

  Future<void> say(WidgetTester tester, String name) async {
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), name);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
  }

  testWidgets('a new company goes on the list', (tester) async {
    await open(tester);
    final asked = askNewCompany(page);
    await say(tester, 'Parle');
    expect(await asked, 'Parle');
    expect(
      shop.settings.companies,
      containsAll(['Britannia', 'Tata', 'Parle']),
    );
  });

  testWidgets('other letters mean the one that is there', (tester) async {
    await open(tester);
    final asked = askNewCompany(page);
    await say(tester, 'TATA');
    expect(await asked, 'Tata');
    expect((await shop.saved())['companies'], ['Britannia', 'Tata']);
  });

  testWidgets('a slip of the finger is asked about', (tester) async {
    await open(tester);
    var asked = askNewCompany(page);
    await say(tester, 'Brittania');
    expect(find.textContaining('You have Britannia already'), findsOneWidget);
    await tester.tap(find.text('Yes, use Britannia'));
    await tester.pumpAndSettle();
    expect(await asked, 'Britannia');
    expect(shop.settings.companies, hasLength(2));

    asked = askNewCompany(page);
    await say(tester, 'Brittania');
    await tester.tap(find.text('No, another one'));
    await tester.pumpAndSettle();
    expect(await asked, 'Brittania');
    expect(shop.settings.companies, hasLength(3));
  });

  testWidgets('"50 g" beside "500 g" is no slip', (tester) async {
    await open(tester);
    final asked = askNewSize(page);
    await say(tester, '50 g');
    expect(await asked, '50 g');
    expect(shop.settings.sizes, ['50 g', '500 g']);
  });

  testWidgets('a place that cannot be is told why', (tester) async {
    await open(tester);
    final asked = askNewPlace(page);
    await say(tester, 'Shop, Godown');
    expect(shop.settings.locations, ['Shop']);
    expect(find.byType(TextField), findsOneWidget);
    await say(tester, 'Shop No. 2');
    expect(await asked, 'Shop No. 2');
  });

  testWidgets('who writes products down may name a maker, not a place', (
    tester,
  ) async {
    await open(tester, person: _Helper({AppPermissions.addProducts}));
    expect(mayAddMakerOrSize(page), isTrue);
    expect(mayAddPlace(page), isFalse);
    expect(mayAddCategory(page), isFalse);
    await open(tester, person: _Helper({AppPermissions.viewProducts}));
    expect(mayAddMakerOrSize(page), isFalse);
  });
}
