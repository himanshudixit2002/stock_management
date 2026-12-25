import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/config/permissions.dart';
import 'package:stock_management/config/right_needs.dart';
import 'package:stock_management/models/role_model.dart';

void main() {
  final none = AppPermissions.allFalse();
  Set<String> on(Map<String, bool> rights) => {
    for (final e in rights.entries)
      if (e.value) e.key,
  };

  test('names only rights there are, and never itself', () {
    final all = AppPermissions.allKeys.toSet();
    for (final MapEntry(:key, :value) in RightNeeds.of.entries) {
      expect(all, contains(key));
      expect(all, containsAll(value));
      expect(value.toSet(), hasLength(value.length), reason: key);
      expect(RightNeeds.neededFor(key), isNot(contains(key)));
      expect(RightNeeds.neededFor(key), isNotEmpty);
    }
  });

  test('the counter brings all that a sale needs', () {
    final rights = RightNeeds.switched(none, AppPermissions.useFastPos, true);
    expect(on(rights), {
      AppPermissions.useFastPos,
      AppPermissions.createInvoices,
      AppPermissions.viewInvoices,
      AppPermissions.stockOut,
    });
  });

  test('without what it needs a right goes too, and nothing else', () {
    var rights = RightNeeds.switched(none, AppPermissions.useFastPos, true);
    rights = RightNeeds.switched(rights, AppPermissions.exportData, true);
    rights = RightNeeds.switched(rights, AppPermissions.stockOut, false);
    expect(on(rights), {
      AppPermissions.viewInvoices,
      AppPermissions.exportData,
    });
  });

  test('a switch says what else it switched', () {
    final before = RightNeeds.switched(none, AppPermissions.stockOut, true);
    final after = RightNeeds.switched(
      before,
      AppPermissions.createInvoices,
      true,
    );
    expect(RightNeeds.changed(before, after), {
      AppPermissions.createInvoices: true,
      AppPermissions.viewInvoices: true,
    });
    expect(RightNeeds.changed(before, before), isEmpty);
  });

  test('the ready roles hold what their own rights need', () {
    for (final role in RoleModel.defaultRoles('c')) {
      final has = on(role.permissions);
      for (final right in has) {
        expect(
          has,
          containsAll(RightNeeds.neededFor(right)),
          reason: '${role.name}: ${AppPermissions.labelFor(right)}',
        );
      }
    }
  });

  test('nobody is offered the rights that open all the others', () {
    for (final key in AppPermissions.ownersOnly) {
      expect(AppPermissions.isOffered(key, on: false), isFalse);
      expect(
        AppPermissions.isOffered(key, on: true),
        isTrue,
        reason: 'to end it',
      );
    }
    for (final key in AppPermissions.asksNothing) {
      expect(AppPermissions.isOffered(key, on: true), isFalse);
    }
    expect(
      AppPermissions.isOffered(AppPermissions.viewCosts, on: false),
      isTrue,
    );
  });
}
