import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/billing_settings_model.dart';
import 'package:stock_management/models/role_model.dart';
import 'package:stock_management/models/user_model.dart';
import 'package:stock_management/utils/linked_order_policy.dart';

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

void main() {
  test('linked orders are only asked for by people who may create them', () {
    const settings = BillingSettings();
    expect(linkedOrdersFor(_userWith(RoleModel.staffRoleId), settings), (
      sales: false,
      purchase: false,
    ));
    for (final role in const [RoleModel.ownerRoleId, RoleModel.managerRoleId]) {
      expect(linkedOrdersFor(_userWith(role), settings), (
        sales: true,
        purchase: true,
      ));
    }
  });

  test('the setting still switches them off', () {
    expect(
      linkedOrdersFor(
        _userWith(RoleModel.ownerRoleId),
        const BillingSettings(autoCreateSalesOrderForStandaloneSales: false),
      ),
      (sales: false, purchase: true),
    );
  });
}
