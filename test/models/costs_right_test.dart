import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/config/permissions.dart';
import 'package:stock_management/models/role_model.dart';
import 'package:stock_management/providers/role_provider.dart';

void main() {
  RoleModel role(Map<String, bool> rights) =>
      RoleModel.fromMap({'name': 'Helper', 'permissions': rights}, id: 'r');
  bool sees(Map<String, bool> rights) =>
      role(rights).hasPermission(AppPermissions.viewCosts);

  test('a role from before this right keeps seeing what it saw', () {
    expect(sees({}), isFalse);
    expect(sees({AppPermissions.viewProducts: true}), isFalse);
    expect(sees({AppPermissions.editProducts: true}), isTrue);
    expect(sees({AppPermissions.viewReports: true}), isTrue);
  });

  test('once it was answered, the answer counts', () {
    expect(
      sees({
        AppPermissions.editProducts: true,
        AppPermissions.viewCosts: false,
      }),
      isFalse,
    );
    expect(sees({AppPermissions.viewCosts: true}), isTrue);
  });

  test('the ready roles', () {
    final roles = {for (final r in RoleModel.defaultRoles('c')) r.id: r};
    bool costs(String id) => roles[id]!.hasPermission(AppPermissions.viewCosts);
    expect(costs(RoleModel.ownerRoleId), isTrue);
    expect(costs(RoleModel.adminRoleId), isTrue);
    expect(costs(RoleModel.managerRoleId), isTrue);
    expect(costs(RoleModel.staffRoleId), isFalse);
  });

  test('a special right for one person counts like the role did', () {
    Map<String, bool> with_(Map<String, bool> special) =>
        RoleProvider.withSpecial(AppPermissions.allFalse(), special);
    expect(with_({AppPermissions.editProducts: true})['canViewCosts'], isTrue);
    expect(
      with_({
        AppPermissions.editProducts: true,
        AppPermissions.viewCosts: false,
      })['canViewCosts'],
      isFalse,
    );
    expect(with_({AppPermissions.addProducts: true})['canViewCosts'], isFalse);
  });
}
