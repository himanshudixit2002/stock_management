import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/role_model.dart';
import 'package:stock_management/models/user_model.dart';

import '../helpers/firebase_test_setup.dart';
import 'pos/pos_test_app.dart';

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

/// Rings up one tea and presses Finish, as someone with the role [roleId].
Future<PosTestApp> _sell(
  WidgetTester tester,
  String roleId, {
  Future<void> Function(PosTestApp app)? beforeFinish,
}) async {
  final app = PosTestApp(user: _userWith(roleId));
  await app.pump(tester);
  await tester.tap(
    find
        .ancestor(of: find.text('Assam Tea'), matching: find.byType(InkWell))
        .first,
  );
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('pos-pay')));
  await tester.pumpAndSettle();
  await beforeFinish?.call(app);
  await tester.tap(find.byKey(const Key('pos-finish')));
  await tester.pumpAndSettle();
  return app;
}

void main() {
  setUpAll(setupFirebaseForTests);

  testWidgets('default Staff sells without asking for a sales order', (
    tester,
  ) async {
    final app = await _sell(tester, RoleModel.staffRoleId);
    expect(find.text('Sale saved'), findsOneWidget);
    final invoice = (await app.stored('invoices')).single;
    expect(invoice['invoiceNumber'], 'INV-0001');
    expect(invoice['status'], 'paid');
    expect(invoice['stockDeducted'], isTrue);
    expect(await app.stored('salesOrders'), isEmpty);
  });

  testWidgets('a manager still gets the linked order', (tester) async {
    final app = await _sell(tester, RoleModel.managerRoleId);
    expect(find.text('Sale saved'), findsOneWidget);
    expect(await app.stored('salesOrders'), hasLength(1));
  });

  testWidgets('a failed sale says why, on top of the payment panel', (
    tester,
  ) async {
    final app = await _sell(
      tester,
      RoleModel.staffRoleId,
      // Someone deletes the product while the customer is paying.
      beforeFinish: (app) =>
          app.company.collection('products').doc('tea').delete(),
    );
    expect(find.text('Sale saved'), findsNothing);
    expect(find.textContaining('Assam Tea').hitTestable(), findsWidgets);
    expect(
      find
          .textContaining(RegExp('not in your products|not saved'))
          .hitTestable(),
      findsOneWidget,
    );
    expect(find.byKey(const Key('pos-finish')), findsOneWidget);
    // Nothing half-done: no draft, no used-up number.
    expect(await app.stored('invoices'), isEmpty);
    final company = (await app.company.get()).data()!;
    expect((company['counts'] as Map)['invoices'], 0);
  });
}
