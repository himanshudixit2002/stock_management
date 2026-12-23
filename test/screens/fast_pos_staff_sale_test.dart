import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:stock_management/config/theme.dart';
import 'package:stock_management/models/billing_settings_model.dart';
import 'package:stock_management/models/invoice_model.dart';
import 'package:stock_management/models/product_model.dart';
import 'package:stock_management/models/role_model.dart';
import 'package:stock_management/models/user_model.dart';
import 'package:stock_management/providers/auth_provider.dart';
import 'package:stock_management/providers/billing_provider.dart';
import 'package:stock_management/providers/billing_settings_provider.dart';
import 'package:stock_management/providers/customer_provider.dart';
import 'package:stock_management/providers/favorites_provider.dart';
import 'package:stock_management/providers/price_list_provider.dart';
import 'package:stock_management/providers/product_provider.dart';
import 'package:stock_management/providers/register_session_provider.dart';
import 'package:stock_management/providers/settings_provider.dart';
import 'package:stock_management/screens/pos/fast_pos_screen.dart';
import 'package:stock_management/utils/linked_order_policy.dart';

import '../helpers/firebase_test_setup.dart';

/// Someone holding exactly the default role [roleId] a new workspace gets.
UserModel _userWith(String roleId) {
  final role = RoleModel.defaultRoles('c1').firstWhere((r) => r.id == roleId);
  return UserModel(
    uid: 'u1',
    name: roleId,
    email: '$roleId@shop.com',
    role: RoleModel.userRoleFieldForRoleId(roleId),
    roleId: roleId,
    companyId: 'c1',
    createdAt: DateTime(2026),
  )..resolvedPermissions = role.permissions;
}

class _Auth extends AuthProvider {
  _Auth(this.user);
  final UserModel user;
  @override
  UserModel? get currentUser => user;
}

class _Products extends ProductProvider {
  @override
  List<ProductModel> get analyticsProducts => [
    ProductModel(
      id: 'p1',
      name: 'Assam Tea',
      categoryId: 'c',
      quantity: 20,
      locationQuantities: const {'Main': 20},
      sellingPrice: 40,
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    ),
  ];
  @override
  bool get isLoadingAnalytics => false;
  @override
  void invalidateAnalytics() {}
  @override
  Future<void> loadAnalytics({bool force = false}) async {}
}

class _Billing extends BillingProvider {
  _Billing({this.failure});
  final String? failure;
  bool? askedForOrder;

  @override
  String? get errorMessage => failure;
  @override
  Future<String?> getNextInvoiceNumber(
    String prefix, {
    InvoiceType type = InvoiceType.sales,
  }) async => 'INV-0001';
  @override
  Future<String?> addInvoice(
    InvoiceModel incoming, {
    String userId = '',
    String userName = '',
    String defaultLocation = 'Main',
    bool autoCreateStandaloneSalesOrder = false,
    bool autoCreateStandalonePurchaseOrder = false,
  }) async {
    askedForOrder = autoCreateStandaloneSalesOrder;
    return failure == null ? 'inv1' : null;
  }
}

Future<void> _sell(WidgetTester tester, String role, _Billing billing) async {
  tester.view.physicalSize = const Size(520, 960);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<AuthProvider>(
          create: (_) => _Auth(_userWith(role)),
        ),
        ChangeNotifierProvider<ProductProvider>(create: (_) => _Products()),
        ChangeNotifierProvider(create: (_) => SettingsProvider()),
        ChangeNotifierProvider(create: (_) => RegisterSessionProvider()),
        ChangeNotifierProvider(create: (_) => BillingSettingsProvider()),
        ChangeNotifierProvider<BillingProvider>.value(value: billing),
        ChangeNotifierProvider(create: (_) => CustomerProvider()),
        ChangeNotifierProvider(create: (_) => FavoritesProvider()),
        ChangeNotifierProvider(create: (_) => PriceListProvider()),
      ],
      child: MaterialApp(
        theme: AppTheme.lightTheme,
        home: const FastPosScreen(),
      ),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text('Search products'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Assam Tea'));
  await tester.tap(find.text('Done'));
  await tester.pumpAndSettle();
  // The "Added" message covers the checkout bar until it leaves.
  await tester.pump(const Duration(seconds: 2));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Checkout'));
  await tester.pumpAndSettle();
  await tester.tap(find.textContaining('Complete Sale'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

void main() {
  setUpAll(setupFirebaseForTests);

  testWidgets('default Staff sells without asking for a sales order', (
    tester,
  ) async {
    final billing = _Billing();
    await _sell(tester, RoleModel.staffRoleId, billing);
    expect(billing.askedForOrder, isFalse);
    expect(find.text('Sale saved: INV-0001'), findsOneWidget);
    await tester.pumpAndSettle(const Duration(seconds: 2));
  });

  testWidgets('a manager still gets the linked order', (tester) async {
    final billing = _Billing();
    await _sell(tester, RoleModel.managerRoleId, billing);
    expect(billing.askedForOrder, isTrue);
    await tester.pumpAndSettle(const Duration(seconds: 2));
  });

  testWidgets('a failed sale says why, on top of the checkout sheet', (
    tester,
  ) async {
    await _sell(
      tester,
      RoleModel.staffRoleId,
      _Billing(failure: 'The stock could not be taken out.'),
    );
    final message = find.byKey(const Key('fast-pos-checkout-error'));
    expect(message.hitTestable(), findsOneWidget);
    expect(find.text('The stock could not be taken out.'), findsOneWidget);
    expect(find.textContaining('Complete Sale'), findsOneWidget);
  });

  test('the setting still decides for people who may create orders', () {
    final owner = _userWith(RoleModel.ownerRoleId);
    final staff = _userWith(RoleModel.staffRoleId);
    expect(linkedOrdersFor(owner, const BillingSettings()), (
      sales: true,
      purchase: true,
    ));
    expect(linkedOrdersFor(staff, const BillingSettings()), (
      sales: false,
      purchase: false,
    ));
    expect(
      linkedOrdersFor(
        owner,
        const BillingSettings(autoCreateSalesOrderForStandaloneSales: false),
      ),
      (sales: false, purchase: true),
    );
  });
}
